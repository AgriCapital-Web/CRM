-- AgriCapital 360 : collaboration multi-utilisateurs, invitations, réunions privées et messagerie professionnelle
BEGIN;

-- Tâches avec plusieurs collaborateurs associés.
CREATE TABLE IF NOT EXISTS public.workspace_task_participants (
  task_id uuid NOT NULL REFERENCES public.workspace_tasks(id) ON DELETE CASCADE,
  profile_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  created_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (task_id, profile_id)
);
CREATE INDEX IF NOT EXISTS idx_workspace_task_participants_profile ON public.workspace_task_participants(profile_id, task_id);
ALTER TABLE public.workspace_task_participants ENABLE ROW LEVEL SECURITY;
GRANT SELECT, INSERT, DELETE ON public.workspace_task_participants TO authenticated;

CREATE OR REPLACE FUNCTION public.workspace_task_is_creator(p_task_id uuid, p_profile_id uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public','pg_temp'
AS $func$ SELECT p_profile_id=public.internal_current_profile_id() AND EXISTS (SELECT 1 FROM public.workspace_tasks t WHERE t.id=p_task_id AND t.created_by_profile_id=p_profile_id) $func$;
REVOKE ALL ON FUNCTION public.workspace_task_is_creator(uuid,uuid) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.workspace_task_is_creator(uuid,uuid) TO authenticated;

CREATE OR REPLACE FUNCTION public.workspace_task_has_participant(p_task_id uuid,p_profile_id uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public','pg_temp'
AS $func$ SELECT p_profile_id=public.internal_current_profile_id() AND EXISTS (SELECT 1 FROM public.workspace_task_participants tp WHERE tp.task_id=p_task_id AND tp.profile_id=p_profile_id) $func$;
REVOKE ALL ON FUNCTION public.workspace_task_has_participant(uuid,uuid) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.workspace_task_has_participant(uuid,uuid) TO authenticated;

DROP POLICY IF EXISTS workspace_tasks_read ON public.workspace_tasks;
CREATE POLICY workspace_tasks_read ON public.workspace_tasks FOR SELECT TO authenticated USING (
  created_by_profile_id=public.internal_current_profile_id()
  OR assigned_to_profile_id=public.internal_current_profile_id()
  OR public.workspace_task_has_participant(id,public.internal_current_profile_id())
  OR private.crm_user_can_access_profile_in_district(auth.uid(),created_by_profile_id)
  OR private.crm_user_can_access_profile_in_district(auth.uid(),assigned_to_profile_id)
);
DROP POLICY IF EXISTS workspace_tasks_update ON public.workspace_tasks;
CREATE POLICY workspace_tasks_update ON public.workspace_tasks FOR UPDATE TO authenticated USING (
  created_by_profile_id=public.internal_current_profile_id()
  OR assigned_to_profile_id=public.internal_current_profile_id()
  OR public.workspace_task_has_participant(id,public.internal_current_profile_id())
  OR private.crm_user_can_access_profile_in_district(auth.uid(),created_by_profile_id)
) WITH CHECK (
  created_by_profile_id=public.internal_current_profile_id()
  OR assigned_to_profile_id=public.internal_current_profile_id()
  OR public.workspace_task_has_participant(id,public.internal_current_profile_id())
  OR private.crm_user_can_access_profile_in_district(auth.uid(),created_by_profile_id)
);
DROP POLICY IF EXISTS workspace_task_participants_read ON public.workspace_task_participants;
CREATE POLICY workspace_task_participants_read ON public.workspace_task_participants FOR SELECT TO authenticated USING (
  profile_id=public.internal_current_profile_id() OR public.workspace_task_is_creator(task_id,public.internal_current_profile_id())
);
DROP POLICY IF EXISTS workspace_task_participants_insert ON public.workspace_task_participants;
CREATE POLICY workspace_task_participants_insert ON public.workspace_task_participants FOR INSERT TO authenticated WITH CHECK (
  public.workspace_task_is_creator(task_id,public.internal_current_profile_id()) OR private.crm_is_global_admin(auth.uid())
);
DROP POLICY IF EXISTS workspace_task_participants_delete ON public.workspace_task_participants;
CREATE POLICY workspace_task_participants_delete ON public.workspace_task_participants FOR DELETE TO authenticated USING (
  public.workspace_task_is_creator(task_id,public.internal_current_profile_id()) OR private.crm_is_global_admin(auth.uid())
);

-- Notification du responsable principal et de chaque collaborateur ajouté à une tâche.
CREATE OR REPLACE FUNCTION public.workspace_notify_task_assignment()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public','pg_temp'
AS $$
DECLARE v_user_id uuid; v_actor text;
BEGIN
  IF NEW.assigned_to_profile_id IS NOT NULL
     AND NEW.assigned_to_profile_id IS DISTINCT FROM NEW.created_by_profile_id
     AND (TG_OP='INSERT' OR NEW.assigned_to_profile_id IS DISTINCT FROM OLD.assigned_to_profile_id) THEN
    INSERT INTO public.workspace_notifications(recipient_profile_id,actor_profile_id,notification_type,title,body,target_path,entity_type,entity_id)
    VALUES(NEW.assigned_to_profile_id,NEW.created_by_profile_id,'task_assigned','Nouvelle tâche attribuée',NEW.title,'/connect?module=activities','workspace_task',NEW.id);
    SELECT user_id INTO v_user_id FROM public.profiles WHERE id=NEW.assigned_to_profile_id AND actif=true;
    SELECT nom_complet INTO v_actor FROM public.profiles WHERE id=NEW.created_by_profile_id;
    IF v_user_id IS NOT NULL THEN
      PERFORM public.notification_emit_event('workspace_task_assignment',jsonb_build_object(
        'user_id',v_user_id,'task_id',NEW.id,'title',NEW.title,'acteur',COALESCE(v_actor,'Votre responsable'),
        'url','https://app.agricapital.ci/connect?module=activities',
        'due_label',CASE WHEN NEW.due_at IS NULL THEN '' ELSE ' — échéance '||to_char(NEW.due_at AT TIME ZONE 'Africa/Abidjan','DD/MM/YYYY HH24:MI') END,
        'dedupe_key','workspace_task_assignment:'||NEW.id::text||':'||NEW.assigned_to_profile_id::text));
    END IF;
  END IF;
  RETURN NEW;
END;
$$;
CREATE OR REPLACE FUNCTION public.workspace_notify_task_participant()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public','pg_temp'
AS $$
DECLARE t public.workspace_tasks%rowtype; v_user_id uuid; v_actor text;
BEGIN
  SELECT * INTO t FROM public.workspace_tasks WHERE id=NEW.task_id;
  IF NOT FOUND OR NEW.profile_id IS NULL OR NEW.profile_id=t.created_by_profile_id OR NEW.profile_id=t.assigned_to_profile_id THEN RETURN NEW; END IF;
  INSERT INTO public.workspace_notifications(recipient_profile_id,actor_profile_id,notification_type,title,body,target_path,entity_type,entity_id)
  VALUES(NEW.profile_id,t.created_by_profile_id,'task_assigned','Vous participez à une tâche',t.title,'/connect?module=activities','workspace_task',t.id);
  SELECT user_id INTO v_user_id FROM public.profiles WHERE id=NEW.profile_id AND actif=true;
  SELECT nom_complet INTO v_actor FROM public.profiles WHERE id=t.created_by_profile_id;
  IF v_user_id IS NOT NULL THEN
    PERFORM public.notification_emit_event('workspace_task_assignment',jsonb_build_object(
      'user_id',v_user_id,'task_id',t.id,'title',t.title,'acteur',COALESCE(v_actor,'Votre responsable'),
      'url','https://app.agricapital.ci/connect?module=activities',
      'due_label',CASE WHEN t.due_at IS NULL THEN '' ELSE ' — échéance '||to_char(t.due_at AT TIME ZONE 'Africa/Abidjan','DD/MM/YYYY HH24:MI') END,
      'dedupe_key','workspace_task_assignment:'||t.id::text||':'||NEW.profile_id::text));
  END IF;
  RETURN NEW;
END;
$$;
DROP TRIGGER IF EXISTS workspace_tasks_notify_assignment ON public.workspace_tasks;
CREATE TRIGGER workspace_tasks_notify_assignment AFTER INSERT OR UPDATE OF assigned_to_profile_id ON public.workspace_tasks FOR EACH ROW EXECUTE FUNCTION public.workspace_notify_task_assignment();
DROP TRIGGER IF EXISTS workspace_task_participants_notify ON public.workspace_task_participants;
CREATE TRIGGER workspace_task_participants_notify AFTER INSERT ON public.workspace_task_participants FOR EACH ROW EXECUTE FUNCTION public.workspace_notify_task_participant();

-- Invitations d'événements et de réunions : notification interne, e-mail et WhatsApp.
CREATE OR REPLACE FUNCTION public.workspace_notify_event_participant()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public','pg_temp'
AS $$
DECLARE e public.workspace_events%rowtype; v_user_id uuid; v_actor text; v_room text; v_join text; v_code text; v_target text;
BEGIN
  SELECT * INTO e FROM public.workspace_events WHERE id=NEW.event_id;
  IF NOT FOUND OR NEW.profile_id IS NULL OR NEW.profile_id=e.created_by_profile_id THEN RETURN NEW; END IF;
  SELECT user_id INTO v_user_id FROM public.profiles WHERE id=NEW.profile_id AND actif=true;
  SELECT nom_complet INTO v_actor FROM public.profiles WHERE id=e.created_by_profile_id;
  IF e.linked_meeting_id IS NOT NULL OR e.event_type='meeting' THEN
    SELECT provider_room_id,join_url INTO v_room,v_join FROM public.internal_meetings WHERE id=e.linked_meeting_id;
    v_code:='workspace_meeting_invitation';
    v_target:=CASE WHEN v_room IS NOT NULL THEN '/reunion/'||v_room ELSE '/connect?module=activities' END;
  ELSE
    v_code:='workspace_event_invitation'; v_target:='/connect?module=activities';
  END IF;
  INSERT INTO public.workspace_notifications(recipient_profile_id,actor_profile_id,notification_type,title,body,target_path,entity_type,entity_id)
  VALUES(NEW.profile_id,e.created_by_profile_id,CASE WHEN v_code='workspace_meeting_invitation' THEN 'meeting_invitation' ELSE 'event_invitation' END,
    CASE WHEN v_code='workspace_meeting_invitation' THEN 'Invitation à une réunion' ELSE 'Invitation à un événement' END,
    e.title||' — '||to_char(e.starts_at AT TIME ZONE 'Africa/Abidjan','DD/MM/YYYY HH24:MI'),v_target,'workspace_event',e.id);
  IF v_user_id IS NOT NULL THEN
    PERFORM public.notification_emit_event(v_code,jsonb_build_object(
      'user_id',v_user_id,'event_id',e.id,'meeting_id',e.linked_meeting_id,'title',e.title,
      'starts_at',to_char(e.starts_at AT TIME ZONE 'Africa/Abidjan','DD/MM/YYYY HH24:MI'),
      'acteur',COALESCE(v_actor,'Votre responsable'),
      'url',COALESCE(v_join,'https://app.agricapital.ci/connect?module=activities'),'join_url',v_join,
      'dedupe_key',v_code||':'||e.id::text||':'||NEW.profile_id::text));
  END IF;
  RETURN NEW;
END;
$$;
DROP TRIGGER IF EXISTS workspace_event_participants_notify ON public.workspace_event_participants;
CREATE TRIGGER workspace_event_participants_notify AFTER INSERT ON public.workspace_event_participants FOR EACH ROW EXECUTE FUNCTION public.workspace_notify_event_participant();

CREATE OR REPLACE FUNCTION public.workspace_sync_meeting_participant_to_event()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public','pg_temp'
AS $$
DECLARE v_event_id uuid;
BEGIN
  SELECT id INTO v_event_id FROM public.workspace_events WHERE linked_meeting_id=NEW.meeting_id LIMIT 1;
  IF v_event_id IS NOT NULL THEN
    INSERT INTO public.workspace_event_participants(event_id,profile_id,response)
    VALUES(v_event_id,NEW.profile_id,COALESCE(NEW.response,'pending'))
    ON CONFLICT(event_id,profile_id) DO UPDATE SET response=EXCLUDED.response;
  END IF;
  RETURN NEW;
END;
$$;
DROP TRIGGER IF EXISTS internal_meeting_participants_sync_event ON public.internal_meeting_participants;
CREATE TRIGGER internal_meeting_participants_sync_event AFTER INSERT OR UPDATE OF response ON public.internal_meeting_participants
FOR EACH ROW EXECUTE FUNCTION public.workspace_sync_meeting_participant_to_event();

INSERT INTO public.notification_automations(code,nom,description,evenement,canal,sujet,contenu,criteres,conditions,actif,cooldown_minutes,media_attachments)
VALUES
('workspace_task_assignment_email','Affectation de tâche — e-mail','Alerte e-mail au collaborateur affecté.','workspace_task_assignment','email','Nouvelle tâche AgriCapital : {{title}}','Bonjour {dernier_prenom_nom}, {{acteur}} vous a attribué « {{title}} »{{due_label}}. Détails : {{url}}','{"audience":"equipe","has_email":true}'::jsonb,'{}'::jsonb,true,0,'[]'::jsonb),
('workspace_task_assignment_whatsapp','Affectation de tâche — WhatsApp','Alerte WhatsApp au collaborateur affecté.','workspace_task_assignment','whatsapp',NULL,'Bonjour {dernier_prenom_nom}, {{acteur}} vous a attribué « {{title}} »{{due_label}}. Détails : {{url}}','{"audience":"equipe","has_phone":true}'::jsonb,'{}'::jsonb,true,0,'[]'::jsonb),
('workspace_event_invitation_email','Invitation événement — e-mail','Invitation e-mail aux participants.','workspace_event_invitation','email','Invitation AgriCapital : {{title}}','Bonjour {dernier_prenom_nom}, {{acteur}} vous invite à « {{title}} » le {{starts_at}}. Détails : {{url}}','{"audience":"equipe","has_email":true}'::jsonb,'{}'::jsonb,true,0,'[]'::jsonb),
('workspace_event_invitation_whatsapp','Invitation événement — WhatsApp','Invitation WhatsApp aux participants.','workspace_event_invitation','whatsapp',NULL,'Bonjour {dernier_prenom_nom}, {{acteur}} vous invite à « {{title}} » le {{starts_at}}. Détails : {{url}}','{"audience":"equipe","has_phone":true}'::jsonb,'{}'::jsonb,true,0,'[]'::jsonb),
('workspace_meeting_invitation_email','Invitation réunion — e-mail','Lien de connexion envoyé aux participants.','workspace_meeting_invitation','email','Réunion AgriCapital : {{title}}','Bonjour {dernier_prenom_nom}, {{acteur}} vous invite à « {{title}} » le {{starts_at}}. Rejoindre : {{url}}','{"audience":"equipe","has_email":true}'::jsonb,'{}'::jsonb,true,0,'[]'::jsonb),
('workspace_meeting_invitation_whatsapp','Invitation réunion — WhatsApp','Lien de connexion envoyé aux participants.','workspace_meeting_invitation','whatsapp',NULL,'Bonjour {dernier_prenom_nom}, réunion « {{title}} » le {{starts_at}}. Rejoindre : {{url}}','{"audience":"equipe","has_phone":true}'::jsonb,'{}'::jsonb,true,0,'[]'::jsonb)
ON CONFLICT(code) DO UPDATE SET nom=EXCLUDED.nom,description=EXCLUDED.description,evenement=EXCLUDED.evenement,canal=EXCLUDED.canal,sujet=EXCLUDED.sujet,contenu=EXCLUDED.contenu,criteres=EXCLUDED.criteres,conditions=EXCLUDED.conditions,actif=true,cooldown_minutes=0,media_attachments='[]'::jsonb;

-- Les canaux Realtime privés ne sont accessibles qu'aux participants inscrits à la réunion.
GRANT EXECUTE ON FUNCTION public.internal_can_read_meeting(uuid) TO authenticated;
DROP POLICY IF EXISTS agricapital_meeting_private_broadcast_read ON realtime.messages;
CREATE POLICY agricapital_meeting_private_broadcast_read ON realtime.messages FOR SELECT TO authenticated USING (
  extension IN ('broadcast','presence') AND split_part(realtime.topic(),':',1)='agricapital-meeting'
  AND CASE WHEN split_part(realtime.topic(),':',2) ~ '^[0-9a-fA-F-]{36}$' THEN public.internal_can_read_meeting(split_part(realtime.topic(),':',2)::uuid) ELSE false END
);
DROP POLICY IF EXISTS agricapital_meeting_private_broadcast_write ON realtime.messages;
CREATE POLICY agricapital_meeting_private_broadcast_write ON realtime.messages FOR INSERT TO authenticated WITH CHECK (
  extension IN ('broadcast','presence') AND split_part(realtime.topic(),':',1)='agricapital-meeting'
  AND CASE WHEN split_part(realtime.topic(),':',2) ~ '^[0-9a-fA-F-]{36}$' THEN public.internal_can_read_meeting(split_part(realtime.topic(),':',2)::uuid) ELSE false END
);

-- Messagerie professionnelle : identifiants IMAP/SMTP chiffrés par le serveur, pas de mot de passe en clair côté navigateur.
CREATE TABLE IF NOT EXISTS public.mailbox_connections (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  owner_user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  owner_profile_id uuid REFERENCES public.profiles(id) ON DELETE SET NULL,
  email_address text NOT NULL CHECK (email_address ~* '^[A-Z0-9._%+-]+@agricapital[.]ci$'),
  display_name text NOT NULL DEFAULT 'AgriCapital',
  imap_host text NOT NULL DEFAULT 'mail.agricapital.ci' CHECK (imap_host='mail.agricapital.ci'),
  imap_port integer NOT NULL DEFAULT 993 CHECK (imap_port=993),
  smtp_host text NOT NULL DEFAULT 'mail.agricapital.ci' CHECK (smtp_host='mail.agricapital.ci'),
  smtp_port integer NOT NULL DEFAULT 465 CHECK (smtp_port IN (465,587)),
  smtp_secure boolean NOT NULL DEFAULT true,
  password_ciphertext text NOT NULL,
  password_iv text NOT NULL,
  password_tag text NOT NULL,
  signature_html text NOT NULL DEFAULT '',
  is_default boolean NOT NULL DEFAULT false,
  last_sync_at timestamptz,
  last_error text,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE(owner_user_id,email_address)
);
ALTER TABLE public.mailbox_connections ENABLE ROW LEVEL SECURITY;
GRANT SELECT,INSERT,UPDATE,DELETE ON public.mailbox_connections TO authenticated;
CREATE POLICY mailbox_connections_owner_select ON public.mailbox_connections FOR SELECT TO authenticated USING (owner_user_id=auth.uid());
CREATE POLICY mailbox_connections_owner_insert ON public.mailbox_connections FOR INSERT TO authenticated WITH CHECK (owner_user_id=auth.uid());
CREATE POLICY mailbox_connections_owner_update ON public.mailbox_connections FOR UPDATE TO authenticated USING (owner_user_id=auth.uid()) WITH CHECK (owner_user_id=auth.uid());
CREATE POLICY mailbox_connections_owner_delete ON public.mailbox_connections FOR DELETE TO authenticated USING (owner_user_id=auth.uid());

CREATE TABLE IF NOT EXISTS public.mail_scheduled_messages (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  owner_user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  mailbox_id uuid NOT NULL REFERENCES public.mailbox_connections(id) ON DELETE CASCADE,
  to_addresses jsonb NOT NULL DEFAULT '[]'::jsonb,
  cc_addresses jsonb NOT NULL DEFAULT '[]'::jsonb,
  bcc_addresses jsonb NOT NULL DEFAULT '[]'::jsonb,
  subject text NOT NULL,
  html_body text NOT NULL DEFAULT '',
  text_body text NOT NULL DEFAULT '',
  attachments jsonb NOT NULL DEFAULT '[]'::jsonb,
  send_at timestamptz NOT NULL,
  status text NOT NULL DEFAULT 'scheduled' CHECK (status IN ('scheduled','processing','sent','failed','cancelled')),
  processing_at timestamptz,
  sent_at timestamptz,
  error_message text,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS idx_mail_scheduled_due ON public.mail_scheduled_messages(status,send_at);
ALTER TABLE public.mail_scheduled_messages ENABLE ROW LEVEL SECURITY;
GRANT SELECT,INSERT,UPDATE,DELETE ON public.mail_scheduled_messages TO authenticated;
CREATE POLICY mail_scheduled_owner_select ON public.mail_scheduled_messages FOR SELECT TO authenticated USING (owner_user_id=auth.uid());
CREATE POLICY mail_scheduled_owner_insert ON public.mail_scheduled_messages FOR INSERT TO authenticated WITH CHECK (owner_user_id=auth.uid() AND EXISTS (SELECT 1 FROM public.mailbox_connections m WHERE m.id=mailbox_id AND m.owner_user_id=auth.uid()));
CREATE POLICY mail_scheduled_owner_update ON public.mail_scheduled_messages FOR UPDATE TO authenticated USING (owner_user_id=auth.uid()) WITH CHECK (owner_user_id=auth.uid() AND EXISTS (SELECT 1 FROM public.mailbox_connections m WHERE m.id=mailbox_id AND m.owner_user_id=auth.uid()));
CREATE POLICY mail_scheduled_owner_delete ON public.mail_scheduled_messages FOR DELETE TO authenticated USING (owner_user_id=auth.uid());

CREATE TABLE IF NOT EXISTS public.mail_drafts (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  owner_user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  mailbox_id uuid NOT NULL REFERENCES public.mailbox_connections(id) ON DELETE CASCADE,
  to_addresses jsonb NOT NULL DEFAULT '[]'::jsonb,
  cc_addresses jsonb NOT NULL DEFAULT '[]'::jsonb,
  bcc_addresses jsonb NOT NULL DEFAULT '[]'::jsonb,
  subject text NOT NULL DEFAULT '',
  html_body text NOT NULL DEFAULT '',
  text_body text NOT NULL DEFAULT '',
  attachments jsonb NOT NULL DEFAULT '[]'::jsonb,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE public.mail_drafts ENABLE ROW LEVEL SECURITY;
GRANT SELECT,INSERT,UPDATE,DELETE ON public.mail_drafts TO authenticated;
CREATE POLICY mail_drafts_owner_select ON public.mail_drafts FOR SELECT TO authenticated USING (owner_user_id=auth.uid());
CREATE POLICY mail_drafts_owner_insert ON public.mail_drafts FOR INSERT TO authenticated WITH CHECK (owner_user_id=auth.uid() AND EXISTS (SELECT 1 FROM public.mailbox_connections m WHERE m.id=mailbox_id AND m.owner_user_id=auth.uid()));
CREATE POLICY mail_drafts_owner_update ON public.mail_drafts FOR UPDATE TO authenticated USING (owner_user_id=auth.uid()) WITH CHECK (owner_user_id=auth.uid() AND EXISTS (SELECT 1 FROM public.mailbox_connections m WHERE m.id=mailbox_id AND m.owner_user_id=auth.uid()));
CREATE POLICY mail_drafts_owner_delete ON public.mail_drafts FOR DELETE TO authenticated USING (owner_user_id=auth.uid());

CREATE OR REPLACE FUNCTION public.mail_claim_due_scheduled_messages(p_secret text)
RETURNS TABLE(id uuid,owner_user_id uuid,mailbox_id uuid,email_address text,display_name text,smtp_host text,smtp_port integer,smtp_secure boolean,password_ciphertext text,password_iv text,password_tag text,to_addresses jsonb,cc_addresses jsonb,bcc_addresses jsonb,subject text,html_body text,text_body text,attachments jsonb)
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public','vault','pg_temp'
AS $$
BEGIN
  IF p_secret IS NULL OR NOT EXISTS (SELECT 1 FROM vault.decrypted_secrets WHERE name='mail_dispatch_secret' AND decrypted_secret=p_secret) THEN RAISE EXCEPTION 'Accès de dispatch refusé'; END IF;
  RETURN QUERY
  WITH due AS (
    SELECT s.id FROM public.mail_scheduled_messages s
    WHERE (s.status='scheduled' AND s.send_at<=now()) OR (s.status='processing' AND s.processing_at<now()-interval '20 minutes')
    ORDER BY s.send_at FOR UPDATE SKIP LOCKED LIMIT 20
  ), claimed AS (
    UPDATE public.mail_scheduled_messages s SET status='processing',processing_at=now(),updated_at=now()
    FROM due d WHERE s.id=d.id RETURNING s.*
  )
  SELECT c.id,c.owner_user_id,m.id,m.email_address,m.display_name,m.smtp_host,m.smtp_port,m.smtp_secure,m.password_ciphertext,m.password_iv,m.password_tag,c.to_addresses,c.cc_addresses,c.bcc_addresses,c.subject,c.html_body,c.text_body,c.attachments
  FROM claimed c JOIN public.mailbox_connections m ON m.id=c.mailbox_id;
END;
$$;
REVOKE ALL ON FUNCTION public.mail_claim_due_scheduled_messages(text) FROM PUBLIC,authenticated;
GRANT EXECUTE ON FUNCTION public.mail_claim_due_scheduled_messages(text) TO anon;

CREATE OR REPLACE FUNCTION public.mail_finish_scheduled_message(p_secret text,p_message_id uuid,p_status text,p_error text DEFAULT NULL)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public','vault','pg_temp'
AS $$
BEGIN
  IF p_secret IS NULL OR NOT EXISTS (SELECT 1 FROM vault.decrypted_secrets WHERE name='mail_dispatch_secret' AND decrypted_secret=p_secret) THEN RAISE EXCEPTION 'Accès de dispatch refusé'; END IF;
  IF p_status NOT IN ('sent','failed') THEN RAISE EXCEPTION 'Statut invalide'; END IF;
  UPDATE public.mail_scheduled_messages SET status=p_status,error_message=left(p_error,2000),sent_at=CASE WHEN p_status='sent' THEN now() ELSE NULL END,updated_at=now()
  WHERE id=p_message_id AND status='processing';
END;
$$;
REVOKE ALL ON FUNCTION public.mail_finish_scheduled_message(text,uuid,text,text) FROM PUBLIC,authenticated;
GRANT EXECUTE ON FUNCTION public.mail_finish_scheduled_message(text,uuid,text,text) TO anon;

-- Vérification publique : ajouter les coordonnées professionnelles pour la carte de visite vCard.
DROP FUNCTION IF EXISTS public.verifier_carte(text);
CREATE FUNCTION public.verifier_carte(_code text)
RETURNS TABLE(matricule text,nom_complet text,poste text,type_contrat text,date_expiration date,statut text,valide boolean,role_code text,date_delivrance date,email text,telephone text,role_label text,photo_url text,photo_bucket text)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public','pg_temp'
AS $$
  SELECT c.matricule,p.nom_complet,COALESCE(c.poste,p.poste),c.type_contrat,c.date_expiration,c.statut,
    (c.statut='active' AND (lower(COALESCE(c.role_code,''))='pdg' OR c.date_expiration IS NULL OR c.date_expiration>=current_date)),
    c.role_code,c.date_delivrance,p.email,p.telephone,p.relation_rh,
    COALESCE(NULLIF(c.photo_url,''),NULLIF(p.photo_url,'')),
    CASE WHEN NULLIF(c.photo_url,'') IS NOT NULL THEN 'cartes-personnel' WHEN NULLIF(p.photo_url,'') IS NOT NULL THEN 'photos-profils' ELSE NULL END
  FROM public.cartes_personnel c JOIN public.profiles p ON p.id=c.profile_id
  WHERE length(_code) BETWEEN 6 AND 64 AND lower(c.code_verification)=lower(_code) LIMIT 1;
$$;
REVOKE ALL ON FUNCTION public.verifier_carte(text) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.verifier_carte(text) TO service_role;

-- PLT-000014 : bénéficiaire = Jacques Kouakou KOUAME. La localité cadastrale reste une donnée géographique.
UPDATE public.plantations SET beneficiaire_profile_id='8ba88290-3264-4ac0-bbf2-6be85a1cbf78'::uuid,
  role_attribution='proprietaire',nom_plantation='Plantation de Jacques Kouakou KOUAME',
  nom='Plantation de Jacques Kouakou KOUAME',updated_at=now()
WHERE id_unique='PLT-000014' AND EXISTS (SELECT 1 FROM public.profiles WHERE id='8ba88290-3264-4ac0-bbf2-6be85a1cbf78'::uuid AND actif=true);
UPDATE public.parcelles SET nom='Parcelle de propriété directe — Jacques Kouakou KOUAME',updated_at=now()
WHERE id=(SELECT parcelle_id FROM public.plantations WHERE id_unique='PLT-000014');

DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_publication_tables WHERE pubname='supabase_realtime' AND schemaname='public' AND tablename='workspace_task_participants') THEN
    ALTER PUBLICATION supabase_realtime ADD TABLE public.workspace_task_participants;
  END IF;
END $$;
UPDATE cron.job SET schedule='* * * * *' WHERE jobname IN ('agricapital-notification-automation','agricapital-360-workspace-webpush-every-minute');
DO $$
DECLARE j record;
BEGIN
  FOR j IN SELECT jobid FROM cron.job WHERE jobname='agricapital-mail-dispatch-every-minute' LOOP PERFORM cron.unschedule(j.jobid); END LOOP;
  PERFORM cron.schedule('agricapital-mail-dispatch-every-minute','* * * * *',$cmd$
    SELECT net.http_post(url := 'https://app.agricapital.ci/api/mail-dispatch',
      headers := jsonb_build_object('Content-Type','application/json','Authorization','Bearer '||COALESCE((SELECT decrypted_secret FROM vault.decrypted_secrets WHERE name='mail_dispatch_secret'),'')),
      body := '{}'::jsonb,timeout_milliseconds := 10000);
  $cmd$);
END $$;
COMMIT;
