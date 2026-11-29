# Sources ouvertes et officielles — base de connaissances du coach HLP

Exercice de recherche demandé par le père (2026-11-30) : les sources **publiques, fiables et
open data** qui servent de base de connaissances citable pour le coach. **Mistral Large 4
reste le modèle principal** (les poids du modèle portent l'intelligence) ; ces sources servent
de **références vérifiables** : règle du prompt système = toute affirmation factuelle du coach
s'appuie sur **au moins deux sources fiables et documentées** de cette liste, citées
(titre + NOR/date + URL + « consulté le JJ/MM/AAAA »).

Toutes les URL ci-dessous ont été vérifiées le 2026-11-30.

## 1. Textes officiels (priorité absolue : programme, épreuves, évaluation)

| Source | Contenu | URL | Licence |
|---|---|---|---|
| **BO de l'Éducation nationale** (recherche par NOR) | tous les arrêtés et notes de service | https://www.education.gouv.fr/bo/ | documents administratifs publics |
| Arrêté du 19-7-2019, **NOR MENE1921255A** (BO spécial n° 8 du 25-7-2019) | **programme HLP terminale** : objets d'étude « La recherche de soi » et « L'Humanité en question », 6 entrées | https://www.education.gouv.fr/bo/19/Special8/MENE1921255A.htm | public |
| Arrêté du 19-7-2019, **NOR MENE1921245A** (même BO spécial n° 8) | programme de **philosophie** terminale (tronc commun) | https://www.education.gouv.fr/bo/19/Special8/MENE1921245A.htm | public |
| **Note de service du 11-9-2026, NOR MENE2622659N** (BO spécial n° 4 du 17-9-2026) | **épreuve terminale HLP à compter de la session 2027** : un texte + 2 questions (interprétation /10 + essai /10), 4 h, coef 16, deux corrections distinctes, maîtrise de la langue | https://www.education.gouv.fr/bo/2026/Hebdo4/MENE2622659N (PDF du BO : https://www.education.gouv.fr/sites/default/files/document/bulletin-officiel-special-ndeg-4-du-17-septembre-2026-521113.pdf) | public |
| **Légifrance** | Code de l'éducation et textes consolidés | https://www.legifrance.gouv.fr/ | Licence ouverte |
| **éduscol** — page HLP voie G | programmes, ressources d'accompagnement, sujets zéro commentés | https://eduscol.education.gouv.fr/5805/programmes-et-ressources-en-humanites-litterature-et-philosophie-voie-g | public |
| éduscol — PDF programme HLP terminale | annexe du programme (objets d'étude, entrées) | https://eduscol.education.gouv.fr/sites/default/files/document/spe255annexe1158920pdf-83922.pdf | public |
| **éduscol — Annales officielles du bac** (voies G et T) | sujets des épreuves des sessions récentes, **dont spécialités et philosophie** | https://eduscol.education.gouv.fr/5199/annales-des-epreuves-du-baccalaureat-des-voies-generale-et-technologique | public |
| Rapports de jury du baccalauréat (éduscol / education.gouv.fr) | statistiques, conseils de correction, analyses des sujets de la session | rechercher « rapport de jury baccalauréat session 2026 » sur https://www.education.gouv.fr/ et https://eduscol.education.gouv.fr/ | public |

> Note : le ministère ne publie **pas de corrigé officiel type** pour l'épreuve HLP. Pour les
> attentes de correction, s'appuyer sur les **rapports de jury officiels** + les **annales éduscol** ;
> qualifier de « non officiels » les corrigés d'éditeurs privés (sites d'annales).

## 2. Open data institutionnels (Licence ouverte Etalab)

| Source | Contenu | URL |
|---|---|---|
| Portail open data du MEN | catalogue national de données (API Opendatasoft) | https://data.education.gouv.fr/ |
| data.gouv.fr — page éducation | principaux jeux de données éducation | https://www.data.gouv.fr/pages/donnees_education |
| API data.gouv.fr | API ouverte du catalogue | https://www.data.gouv.fr/dataservices/api-donnees-ouvertes-de-leducation-nationale |
| Organisation MEN sur data.gouv.fr | 145+ jeux de données (résultats bac, annuaires…) | https://dev.data.gouv.fr/organizations/ministeres-de-leducation-nationale/datasets |
| Dataset « Le baccalauréat par académie » | résultats du bac par académie/voie/session | https://www.data.gouv.fr/datasets/le-baccalaureat-par-academie |
| DEPP — notes d'information open data | chiffres clés (ex. note 26.06 du 17-2-2026, DOI 10.48464/…) | https://www.education.gouv.fr/les-donnees-de-la-depp-disponibles-en-opendata-342478 |

## 3. Textes intégraux et métadonnées littéraires (domaine public, BnF)

| Source | Contenu | URL | Licence |
|---|---|---|---|
| **Gallica — API SRU** | recherche dans le fonds numérisé ; EPUB/texte des œuvres du domaine public (Rousseau, *Émile* ; Hugo, *Ruy Blas* ; Perec, *Je me souviens*…) | `https://gallica.bnf.fr/SRU?operation=searchRetrieve&version=1.2&query=…` — doc : https://api.bnf.fr/fr/api-gallica-de-recherche | métadonnées : Licence ouverte de l'État ; contenus domaine public réutilisables (non commercial, citer la source) |
| Gallica — OPDS et IIIF | catalogue de livres numériques (EPUB) ; images/pages via IIIF | https://gallica.bnf.fr/opds · https://gallica.bnf.fr/iiif/ | idem |
| Catalogue général BnF — SRU | notices bibliographiques et d'autorité | http://catalogue.bnf.fr/api/SRU | Licence ouverte |
| **data.bnf.fr** | fiches auteurs/œuvres/thèmes en RDF + **SPARQL** | endpoint : https://data.bnf.fr/sparql — doc : https://api.bnf.fr/fr/sparql-endpoint-de-databnffr | Licence ouverte de l'État |
| **Wikidata — WDQS** | auteurs, œuvres, dates, mouvements, éditeurs (SPARQL) | https://query.wikidata.org/sparql — doc : https://www.wikidata.org/wiki/Wikidata:SPARQL_query_service | CC0 |

## 4. Règles d'usage pour le coach (à embarquer dans la knowledge du plugin)

1. **Ordre de fiabilité** : BO / Légifrance > éduscol (programmes, annales, rapports de jury) >
   open data MEN/DEPP > BnF (Gallica, data.bnf.fr) > Wikidata > sites privés d'annales
   ( jamais cités comme officiels).
2. **Citer systématiquement** : titre + NOR/date + URL + « consulté le JJ/MM/AAAA ».
3. **Règle des 2 sources** : toute affirmation factuelle du coach doit pouvoir être recoupée
   par au moins deux sources de cette liste (ex. : arrêté BO + éduscol ; ou éduscol + rapport
   de jury).
4. Les **poids de Mistral Large 4** portent le raisonnement ; les **faits cités** viennent de
   ces sources, jamais l'inverse.
5. Les annales déposées localement par l'élève (`annales/`, jamais publiées) restent locales ;
   les sujets récents officiels viennent de la page **Annales éduscol** ci-dessus.

## 5. Veille

- À chaque rentrée : nouveau BO spécial (épreuves de la session suivante), nouvelle note de
  service, mise à jour de la page Annales éduscol.
- Dernière vérification de ce document : **2026-11-30**.
