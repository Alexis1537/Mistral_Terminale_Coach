# Skills Mistral pour le projet Coach HLP

Trois skills prêts à l'emploi, au format Mistral (frontmatter + corps Markdown),
conçus pour être utilisés par Claudia dans **ses propres sessions Vibe** (forfait
étudiant) sur ce repo :

| Skill | Fichier | À quoi il sert |
|---|---|---|
| `design-interview` | `skills/design-interview/SKILL.md` | Pose à Claudia les questions de design une par une (thème, voix, boutons, couleurs…) et note ses réponses dans `design/design-brief.md` |
| `ui-mockup` | `skills/ui-mockup/SKILL.md` | Crée/compare des maquettes HTML dans `design/` et applique le thème choisi à `index.html`, avec les règles d'accessibilité |
| `feature-wizard` | `skills/feature-wizard/SKILL.md` | Transforme son idée de fonctionnalité en build pas à pas (branche, commits, tests, PR) — sa première expérience de code guidée |
| `wow-design` | `skills/wow-design/SKILL.md` | Itère le design avec captures d'écran (Playwright si dispo, sinon captures du Mac) : maquette → screenshot → avis → itération → thème appliqué |

## Installation dans le workspace Mistral de Claudia

1. Sur son Mac, ouvrir Mistral Studio (ou sa session Vibe) avec **son** compte.
2. Créer un skill et coller le contenu du `SKILL.md` correspondant
   (frontmatter compris), ou demander à l'agent Vibe : « enregistre ce skill »
   en lui donnant le fichier.
3. Dans chaque session sur ce repo, dire : « charge les skills design-interview,
   ui-mockup et feature-wizard ».

## Note

Le skill Claude « WOW Design » est bâti sur **Impeccable** + **Playwright** ; il
n'existe pas dans ce workspace Cloud (vérifié : registre des skills, registre des
prompts et bibliothèques de documents). Le skill `wow-design` ci-dessus en reproduit
le workflow côté Mistral/Vibe : checklist de design Impeccable + boucle de captures
d'écran (MCP Playwright si disponible dans la session, sinon captures envoyées par
Claudia depuis son MacBook).
