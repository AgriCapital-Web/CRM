-- Enregistrement atomique d'une demande de remboursement et de l'ajustement du paiement source.

create or replace function public.create_client_refund_request(
  p_client_id uuid,
  p_paiement_id uuid,
  p_montant numeric,
  p_motif text,
  p_mode_remboursement text,
  p_numero_compte text
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_client public.clients%rowtype;
  v_payment public.paiements%rowtype;
  v_summary record;
  v_available numeric;
  v_refund_id uuid;
  v_now timestamptz := now();
begin
  if auth.uid() is null
     or not (
       private.crm_is_global_admin(auth.uid())
       or private.crm_user_has_role_permission(auth.uid(),'clients.manage_money_actions')
     ) then
    raise exception 'Vous ne disposez pas du droit de gérer les remboursements.' using errcode='42501';
  end if;

  if p_client_id is null or p_paiement_id is null
     or p_montant is null or p_montant <= 0 then
    raise exception 'Le client, le paiement et un montant positif sont obligatoires.' using errcode='22023';
  end if;

  select * into v_client
  from public.clients
  where id=p_client_id
  for update;
  if not found then
    raise exception 'Le client est introuvable.' using errcode='P0002';
  end if;

  if coalesce(v_client.statut,'') <> 'actif' then
    raise exception 'Ce client n’est pas actif.' using errcode='22023';
  end if;
  if v_client.type_client = 'beneficiaire_particulier' then
    raise exception 'Les bénéficiaires particuliers ne disposent pas d’actions financières.' using errcode='22023';
  end if;
  if v_client.proprietaire_id is not null
     or lower(coalesce(v_client.type_client_foncier,'')) in ('proprietaire_foncier','propriétaire_foncier','partenaire_foncier')
     or lower(coalesce(v_client.type_client,'')) in ('proprietaire_foncier','propriétaire_foncier','partenaire') then
    raise exception 'Les partenaires et propriétaires fonciers n’ont pas d’actions financières dans ce parcours.' using errcode='22023';
  end if;
  if coalesce(v_client.is_internal,false) then
    raise exception 'Cet actif AgriCapital n’est pas encore transféré à un client.' using errcode='22023';
  end if;

  select montant_total_contrat,reste_a_payer into v_summary
  from public.v_client_synthese
  where client_id=p_client_id;

  if found and coalesce(v_summary.montant_total_contrat,0)>0
     and coalesce(v_summary.reste_a_payer,0)<=0 then
    raise exception 'Le dossier financier du client est soldé : aucune action financière n’est autorisée.' using errcode='22023';
  end if;
  if not found and v_client.contrat_solde_at is not null then
    raise exception 'Le dossier financier du client est soldé : aucune action financière n’est autorisée.' using errcode='22023';
  end if;

  select * into v_payment
  from public.paiements
  where id=p_paiement_id and client_id=p_client_id
  for update;
  if not found then
    raise exception 'Le paiement source n’appartient pas à ce client ou n’existe plus.' using errcode='P0002';
  end if;
  if coalesce(v_payment.statut,'') <> 'valide' then
    raise exception 'Seul un paiement validé peut faire l’objet d’un remboursement.' using errcode='22023';
  end if;

  v_available := coalesce(v_payment.montant_paye,v_payment.montant,0);
  if p_montant > v_available then
    raise exception 'Le remboursement dépasse le montant payé encore disponible (%).',v_available using errcode='22023';
  end if;

  insert into public.remboursements (
    paiement_id,client_id,montant,motif,mode_remboursement,numero_compte,statut
  ) values (
    p_paiement_id,p_client_id,p_montant,nullif(trim(p_motif),''),nullif(trim(p_mode_remboursement),''),
    nullif(trim(p_numero_compte),''),'en_attente'
  ) returning id into v_refund_id;

  update public.paiements
  set montant_paye=v_available-p_montant,
      metadata=coalesce(metadata,'{}'::jsonb) || jsonb_build_object(
        'remboursement',jsonb_build_object(
          'montant',p_montant,
          'date',v_now,
          'notes',p_motif,
          'mode',p_mode_remboursement
        )
      ),
      updated_at=v_now
  where id=p_paiement_id;

  return jsonb_build_object(
    'success',true,
    'refund_id',v_refund_id,
    'payment_id',p_paiement_id,
    'remaining_paid_amount',v_available-p_montant,
    'status','en_attente'
  );
end;
$function$;

revoke all on function public.create_client_refund_request(uuid,uuid,numeric,text,text,text) from public, anon;
grant execute on function public.create_client_refund_request(uuid,uuid,numeric,text,text,text) to authenticated;

notify pgrst, 'reload schema';
