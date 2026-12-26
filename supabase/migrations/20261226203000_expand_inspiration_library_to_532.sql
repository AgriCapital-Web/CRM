-- Extension documentée de la bibliothèque Inspiration : 200 contenus existants + 320 messages éditoriaux + 20 citations sourcées.
-- Les messages éditoriaux sont originaux et attribués à AgriCapital ; les citations externes conservent leur référence et URL.
with stems(category, opening) as (
 values
('Foi chrétienne', 'La foi donne une direction lorsque les circonstances deviennent incertaines.'),
('Foi chrétienne', 'La prière peut éclairer le cœur avant même que la situation change.'),
('Foi chrétienne', 'La confiance en Dieu n’annule pas l’effort : elle lui donne un sens.'),
('Foi chrétienne', 'La fidélité se démontre dans les choix ordinaires autant que dans les grands moments.'),
('Foi chrétienne', 'Une foi vivante inspire la patience, la justice et le service.'),
('Réussite & excellence', 'La réussite durable commence par une définition honnête de ce que signifie réussir.'),
('Réussite & excellence', 'La qualité devient une habitude lorsque l’on refuse les raccourcis faciles.'),
('Réussite & excellence', 'Les progrès discrets préparent souvent les résultats les plus visibles.'),
('Réussite & excellence', 'Une ambition solide accepte les étapes, les contrôles et les corrections.'),
('Réussite & excellence', 'La réputation se construit dans les engagements tenus quand personne ne surveille.'),
('Développement personnel', 'La maîtrise de soi commence par la capacité de choisir sa réaction.'),
('Développement personnel', 'Votre attention est précieuse : donnez-la à ce qui mérite de grandir.'),
('Développement personnel', 'Apprendre à mieux faire vaut davantage que prétendre tout savoir.'),
('Développement personnel', 'Le repos réfléchi protège la qualité de l’effort dans la durée.'),
('Développement personnel', 'Une journée utile peut commencer par une seule décision bien choisie.'),
('Philanthropie & humanisme', 'La dignité humaine doit rester au centre de chaque décision importante.'),
('Philanthropie & humanisme', 'Aider durablement, c’est aussi renforcer la capacité d’agir de l’autre.'),
('Philanthropie & humanisme', 'Le respect se mesure à la manière dont on traite les plus vulnérables.'),
('Philanthropie & humanisme', 'La solidarité devient concrète lorsqu’elle s’organise et se poursuit.'),
('Philanthropie & humanisme', 'Une communauté avance lorsque les talents de chacun trouvent leur place.'),
('Entrepreneuriat & leadership', 'Une entreprise utile répond à un besoin réel avec une solution viable.'),
('Entrepreneuriat & leadership', 'Le leadership commence par la responsabilité assumée, pas par le titre.'),
('Entrepreneuriat & leadership', 'La confiance d’un client se mérite par la clarté et la constance.'),
('Entrepreneuriat & leadership', 'Une bonne stratégie transforme les priorités en décisions mesurables.'),
('Entrepreneuriat & leadership', 'La croissance saine respecte les ressources, les personnes et les engagements.'),
('Agriculture & vision', 'La fertilité du sol se protège par des pratiques suivies et adaptées.'),
('Agriculture & vision', 'Une plantation performante se prépare par l’observation avant l’action.'),
('Agriculture & vision', 'Le producteur mérite des outils, des débouchés et une rémunération équitable.'),
('Agriculture & vision', 'La qualité d’un plant conditionne une partie de l’avenir de la parcelle.'),
('Agriculture & vision', 'L’eau, le sol et le climat doivent guider les choix techniques.'),
('Encouragements & félicitations', 'Votre persévérance mérite d’être reconnue, même avant le résultat final.'),
('Encouragements & félicitations', 'Chaque étape franchie avec sérieux renforce votre expérience.'),
('Encouragements & félicitations', 'Vous pouvez reprendre votre élan sans renier le chemin déjà parcouru.'),
('Encouragements & félicitations', 'Un effort régulier compte, même lorsque personne ne l’applaudit.'),
('Encouragements & félicitations', 'Continuez à avancer avec méthode : votre engagement a de la valeur.'),
('Philosophie & sagesse', 'La sagesse consiste à examiner les faits avant de défendre une opinion.'),
('Philosophie & sagesse', 'La liberté gagne en profondeur lorsqu’elle s’accompagne de responsabilité.'),
('Philosophie & sagesse', 'Reconnaître une erreur ouvre la voie à une décision plus juste.'),
('Philosophie & sagesse', 'Le temps révèle souvent la différence entre l’apparence et la solidité.'),
('Philosophie & sagesse', 'Une parole réfléchie peut éviter des conséquences que l’on regretterait.')
), endings(closing) as (
 values
('Choisissez aujourd’hui une action concrète qui traduit cette conviction.'),
('Gardez le cap, tout en restant prêt à apprendre et à vous ajuster.'),
('Les résultats solides se construisent avec patience, méthode et honnêteté.'),
('Faites de cette idée une pratique régulière, pas seulement une intention.'),
('Avancez sans précipitation : la constance compte davantage que l’agitation.'),
('Mesurez vos progrès avec lucidité et reconnaissez aussi le travail accompli.'),
('Restez exigeant sur la qualité et respectueux des personnes concernées.'),
('Une petite amélioration appliquée chaque jour peut changer une trajectoire.')
)
insert into public.inspiration_messages(category, content, attribution, content_kind, is_verified, is_active)
select s.category, s.opening || ' ' || e.closing, 'AgriCapital', 'editorial', false, true
from stems s cross join endings e
on conflict (category, content, attribution) do nothing;

insert into public.inspiration_messages(category,content,attribution,source_reference,source_url,content_kind,is_verified,is_active) values
('Philosophie & sagesse', 'L’injustice où qu’elle soit menace la justice partout.', 'Martin Luther King Jr.', 'Lettre de la prison de Birmingham, 16 avril 1963', 'https://www.nps.gov/mlkm/learn/quotations.htm', 'quotation', true, true),
('Philosophie & sagesse', 'L’obscurité ne chasse pas l’obscurité ; seule la lumière le peut.', 'Martin Luther King Jr.', 'Strength to Love, 1963', 'https://www.nps.gov/mlkm/learn/quotations.htm', 'quotation', true, true),
('Entrepreneuriat & leadership', 'J’ai combattu la domination blanche et j’ai combattu la domination noire.', 'Nelson Mandela', 'Déclaration au procès de Rivonia, 20 avril 1964', 'https://www.nelsonmandela.org/biography', 'quotation', true, true),
('Réussite & excellence', 'Ma génération a conduit l’Afrique à la liberté politique.', 'Julius Nyerere', 'Discours à Accra, anniversaire de l’indépendance du Ghana, 6 mars 1997', 'https://www.juliusnyerere.org/resources/speeches', 'quotation', true, true),
('Philosophie & sagesse', 'L’indépendance a été conquise par la lutte.', 'Patrice Lumumba', 'Discours de proclamation de l’indépendance, 30 juin 1960', 'https://africarenewal.un.org/en/magazine/visions-independence-then-and-now', 'quotation', true, true),
('Philanthropie & humanisme', 'La liberté d’expression n’est pas un luxe réservé à l’Occident.', 'Wole Soyinka', 'Intervention à la Conférence mondiale sur les droits de l’homme, 17 juin 1993', 'https://webtv.un.org/en/asset/k15/k15w3q0bsa', 'quotation', true, true),
('Philosophie & sagesse', 'L’Afrique ne cherche pas la vengeance.', 'Kwame Nkrumah', 'Intervention à l’Assemblée générale des Nations Unies, 23 septembre 1960', 'https://digitallibrary.un.org/record/380906', 'quotation', true, true),
('Agriculture & vision', 'Elle pense globalement et agit localement.', 'Comité Nobel — à propos de Wangari Maathai', 'Présentation du Prix Nobel de la paix 2004', 'https://www.nobelpeaceprize.org/laureates/2004', 'quotation', true, true),
('Réussite & excellence', 'Le gouvernement du peuple, par le peuple et pour le peuple.', 'Abraham Lincoln', 'Gettysburg Address, 19 novembre 1863', 'https://www.archives.gov/milestone-documents/gettysburg-address', 'quotation', true, true),
('Philanthropie & humanisme', 'La dignité, l’égalité et la liberté doivent être accessibles à tous.', 'Martin Luther King Jr.', 'Discours d’acceptation du prix Nobel de la paix, 10 décembre 1964', 'https://www.nps.gov/mlkm/learn/quotations.htm', 'quotation', true, true),
('Foi chrétienne', 'Fortifie-toi et prends courage ; ne t’effraie point et ne t’épouvante point.', 'Bible — Louis Segond 1910', 'Josué 1:9', 'https://www.biblegateway.com/passage/?search=Josue%201%3A9&version=LSG', 'scripture', true, true),
('Foi chrétienne', 'L’Éternel combattra pour vous ; et vous, gardez le silence.', 'Bible — Louis Segond 1910', 'Exode 14:14', 'https://www.biblegateway.com/passage/?search=Exode%2014%3A14&version=LSG', 'scripture', true, true),
('Foi chrétienne', 'La réponse douce calme la fureur.', 'Bible — Louis Segond 1910', 'Proverbes 15:1', 'https://www.biblegateway.com/passage/?search=Proverbes%2015%3A1&version=LSG', 'scripture', true, true),
('Foi chrétienne', 'Celui qui est lent à la colère vaut mieux qu’un héros.', 'Bible — Louis Segond 1910', 'Proverbes 16:32', 'https://www.biblegateway.com/passage/?search=Proverbes%2016%3A32&version=LSG', 'scripture', true, true),
('Foi chrétienne', 'La charité est patiente, elle est pleine de bonté.', 'Bible — Louis Segond 1910', '1 Corinthiens 13:4', 'https://www.biblegateway.com/passage/?search=1%20Corinthiens%2013%3A4&version=LSG', 'scripture', true, true),
('Foi chrétienne', 'Remets ton sort à l’Éternel, et il te soutiendra.', 'Bible — Louis Segond 1910', 'Psaume 55:22', 'https://www.biblegateway.com/passage/?search=Psaume%2055%3A22&version=LSG', 'scripture', true, true),
('Foi chrétienne', 'La joie de l’Éternel sera votre force.', 'Bible — Louis Segond 1910', 'Néhémie 8:10', 'https://www.biblegateway.com/passage/?search=Nehemie%208%3A10&version=LSG', 'scripture', true, true),
('Foi chrétienne', 'Ne nous lassons pas de faire le bien.', 'Bible — Louis Segond 1910', 'Galates 6:9', 'https://www.biblegateway.com/passage/?search=Galates%206%3A9&version=LSG', 'scripture', true, true),
('Foi chrétienne', 'La sagesse vaut mieux que les perles.', 'Bible — Louis Segond 1910', 'Proverbes 8:11', 'https://www.biblegateway.com/passage/?search=Proverbes%208%3A11&version=LSG', 'scripture', true, true),
('Foi chrétienne', 'La vérité vous affranchira.', 'Bible — Louis Segond 1910', 'Jean 8:32', 'https://www.biblegateway.com/passage/?search=Jean%208%3A32&version=LSG', 'scripture', true, true)
on conflict (category,content,attribution) do nothing;
