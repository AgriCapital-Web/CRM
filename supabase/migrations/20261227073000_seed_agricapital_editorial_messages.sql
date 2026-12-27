-- Messages éditoriaux originaux alignés sur le positionnement AgriCapital.
-- Les pensées signées Inocent KOFFI sont des formulations originales, pas des citations externes.
insert into public.inspiration_messages
  (category, content, attribution, source_reference, source_url, content_kind, is_verified, is_active)
values
  ('Agriculture & vision','La terre ne se valorise pas par les discours, mais par la préparation, le suivi et le travail accompli.','AgriCapital',null,null,'editorial',false,true),
  ('Agriculture & vision','Une plantation durable commence bien avant le premier plant : elle commence par une vision claire et une organisation rigoureuse.','Inocent KOFFI',null,null,'editorial',false,true),
  ('Agriculture & vision','Chaque hectare confié à un projet agricole mérite une méthode, une attention et une responsabilité à la hauteur de son potentiel.','AgriCapital',null,null,'editorial',false,true),
  ('Agriculture & vision','Cultiver l’avenir, c’est prendre aujourd’hui des décisions qui respectent la terre et les générations suivantes.','Inocent KOFFI',null,null,'editorial',false,true),
  ('Agriculture & vision','Le patrimoine agricole se construit dans le temps : par la qualité des plants, la maîtrise du terrain et la constance du suivi.','AgriCapital',null,null,'editorial',false,true),
  ('Agriculture & vision','La croissance d’une plantation se prépare avec des données fiables, des équipes compétentes et des interventions suivies.','Inocent KOFFI',null,null,'editorial',false,true),
  ('Agriculture & vision','La terre est une richesse à développer avec sérieux, pas une promesse à vendre à la légère.','AgriCapital',null,null,'editorial',false,true),
  ('Agriculture & vision','Un projet agricole solide associe vision à long terme, discipline quotidienne et respect des réalités du terrain.','Inocent KOFFI',null,null,'editorial',false,true),
  ('Entrepreneuriat & leadership','Une entreprise durable transforme une ambition en méthode, puis une méthode en résultats vérifiables.','AgriCapital',null,null,'editorial',false,true),
  ('Entrepreneuriat & leadership','Le leadership consiste à donner une direction claire, à écouter le terrain et à assumer les décisions.','Inocent KOFFI',null,null,'editorial',false,true),
  ('Entrepreneuriat & leadership','La confiance grandit lorsque les engagements annoncés correspondent aux actions réellement menées.','AgriCapital',null,null,'editorial',false,true),
  ('Entrepreneuriat & leadership','L’innovation n’a de valeur que lorsqu’elle améliore concrètement le travail, le service ou la décision.','Inocent KOFFI',null,null,'editorial',false,true),
  ('Réussite & excellence','Ne cherchez pas seulement à aller vite ; construisez quelque chose qui peut durer.','AgriCapital',null,null,'editorial',false,true),
  ('Réussite & excellence','Les grandes ambitions deviennent crédibles lorsqu’elles s’appuient sur de petites responsabilités bien assumées.','Inocent KOFFI',null,null,'editorial',false,true),
  ('Réussite & excellence','La discipline d’aujourd’hui prépare les possibilités de demain.','AgriCapital',null,null,'editorial',false,true),
  ('Développement personnel','Même lorsque le chemin paraît long, une action utile accomplie avec constance vous rapproche de votre objectif.','Inocent KOFFI',null,null,'editorial',false,true),
  ('Développement personnel','Apprenez, ajustez votre méthode et recommencez avec davantage de discernement.','AgriCapital',null,null,'editorial',false,true),
  ('Philanthropie & humanisme','La réussite prend une dimension plus grande lorsqu’elle crée aussi des opportunités pour les autres.','Inocent KOFFI',null,null,'editorial',false,true),
  ('Philanthropie & humanisme','Construire ensemble exige du respect, de la transparence et la reconnaissance de chaque contribution.','AgriCapital',null,null,'editorial',false,true),
  ('Philosophie & sagesse','La vision indique la destination ; la patience, la méthode et le courage permettent d’y avancer.','Inocent KOFFI',null,null,'editorial',false,true)
on conflict (category, content, attribution) do nothing;
