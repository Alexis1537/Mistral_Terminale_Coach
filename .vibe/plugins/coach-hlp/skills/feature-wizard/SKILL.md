---
name: feature-wizard
description: Transforme l'idée de fonctionnalité choisie par Claudia en un build guidé pas à pas (découpage en micro-étapes, branche dédiée, commit après chaque étape, test sur son Mac, PR draft) — sa première expérience de codage avec un agent.
---

# Skill : assistant de fonctionnalité (premier code de Claudia)

## Objectif
Guider Claudia dans l'ajout d'**une** fonctionnalité de son choix à l'appli,
en faisant de cette session sa première expérience de codage guidée :
elle décide, l'agent code, elle teste, on itère.

## Procédure

1. Lui faire choisir UNE fonctionnalité (liste d'idées dans `HANDOFF.md`, étape 4,
   ou son idée à elle).
2. Reformuler la feature en une phrase simple et la lui faire valider à voix haute.
3. Découper en 3 à 5 micro-étapes (ex. : ajouter le bouton → sauvegarder la donnée →
   afficher le résultat → tester).
4. Créer la branche `vibe/<feature>-47a097`.
5. Pour chaque micro-étape :
   - expliquer en 2 phrases maximum ce qu'on va changer et pourquoi ;
   - faire le changement ;
   - commit avec un message clair en français ;
   - lui faire tester sur son MacBook et recueillir son avis.
6. Ouvrir une PR draft vers `main` (description : Summary + Vérification).
7. Fin de session : check-list avec elle — a-t-elle compris chaque étape ? sait-elle
   où se trouve le code modifié ?

## Règles pédagogiques

- Jamais de gros bloc de code d'un coup : petites étapes visibles.
- Lui montrer où exactement le code a changé (fichier + nom de la fonction/section).
- L'encourager explicitement à chaque étape réussie.
- Si elle bloque : simplifier la feature, ne pas abandonner.
