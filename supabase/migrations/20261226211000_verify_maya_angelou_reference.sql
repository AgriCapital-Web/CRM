-- Référence primaire vérifiée pour la citation de Maya Angelou sur le courage.
update public.inspiration_messages
set source_url='https://achievement.org/video/maya-angelou-1/',
    source_reference='Entretien Academy of Achievement, 22 janvier 1997 — propos sur le courage et Martin Luther King Jr.',
    is_verified=true,
    updated_at=now()
where attribution='Maya Angelou'
  and content='Sans courage, on ne peut pratiquer durablement aucune autre vertu.';
