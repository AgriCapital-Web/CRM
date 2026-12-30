-- 1. Écritures de sortie dont le lien vers la sortie était vide : on le reprend depuis la sortie qui les référence.
update public.finance_transactions t
   set source_id = e.id
  from public.finance_expenses e
 where e.transaction_id = t.id
   and t.direction = 'sortie' and t.source_type = 'finance_expense' and t.source_id is null;

-- 2. Sortie à 0 alors que l'écriture comptable correspondante est de 5 000 F : le montant de la sortie suit l'écriture.
update public.finance_expenses e
   set total_amount = t.amount, paid_amount = t.amount
  from public.finance_transactions t
 where t.id = e.transaction_id and e.status = 'paid' and e.paid_amount = 0 and t.amount > 0;

-- 3. Montant brut jamais renseigné (0) alors qu'aucun frais n'est appliqué : brut = net.
update public.finance_transactions set gross_amount = amount
 where gross_amount = 0 and amount > 0 and coalesce(fee_applied,false) = false;
update public.finance_expense_payments set gross_amount = amount
 where gross_amount = 0 and amount > 0 and coalesce(fee_applied,false) = false;
