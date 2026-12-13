# Source material derivation

How to turn a student's class materials (textbooks, worksheets, flipbooks) into a study outline that a later agent can use to write *original* explanations and problems. The source is **inspiration**: take its structure, coverage and teaching approach, and keep none of its expression.

Many sources are copyrighted, and some copies students are given are unlicensed. The derived outline should stand on its own, owing the source nothing beyond the ideas.

## Steps

1. **Pin the scope with the user.** Settle each of these before extracting:
   - **Page range:** the viewer page numbers *and* the printed page numbers. They often differ; see the source-type guide.
   - **Output path:** default `localdocs/subject_material/<subject>/<topic>/outline.md`. `localdocs/` is gitignored, so derived material stays local unless the user asks otherwise.
   - **Attribution:** default neutral, meaning no book title, publisher or page numbers in the outline.
   - **Optional sections:** learning objectives, difficulty progression, misconceptions, prerequisites, vocabulary.
   - **Shape:** one file, or several files plus an index.

   Done when every item above has an answer.
2. **Extract paraphrased notes**, one block per page or spread. For AnyFlip flipbooks, follow [`anyflip-extraction.md`](anyflip-extraction.md). Each block records:
   - headings and objectives
   - concepts and rules
   - vocabulary
   - worked-example methods
   - exercise structure (count, grouping, tags, what students do, how difficulty builds, hint types)
   - misconception callouts

   Done when every page in the range has a notes block.
3. **Verify.** Open at least two screenshots, one early and one late, and compare them with the notes. If they diverge, re-extract the spreads that diverge. Done when the sampled spreads match their notes.
4. **Write the outline.** Use the template below. Done when every topic in the range appears and every requested optional section is filled for each topic.
5. **Check the outline is original.** Read it against the notes and confirm that:
   - every sentence is your own wording
   - question values, names and contexts are fresh or generic
   - fictional student characters from the source are described as "a student"
   - the attribution matches what was agreed in step 1

## Outline template

```
# <Topic> — <Year> Topic Outline
<one paragraph: purpose; "generate your own numbers, contexts and diagrams">

## How to use this document
## Prerequisites
## Topic N — <name>          (repeat per topic, in teaching order)
### Learning objectives
### Key facts               (rules, procedures, property tables)
### Vocabulary              (own-words definitions)
### Common misconceptions to target
### Exercise patterns       (task types in order, with scaffolds and tags, described generically)
## Exercise design across the unit
### Within one lesson's practice set
### Unit-level assessment cycle
## Guidance for generating new material
(difficulty ladder, answer format, diagram conventions, suitable contexts, explain-it-back prompts)
```

A finished example lives at `localdocs/subject_material/maths/angles_and_shapes/outline.md`, if that directory exists on this machine.

## What to carry over and what to rewrite

| Carry over (ideas and structure) | Rewrite or replace (expression) |
|---|---|
| Topic order and coverage | Sentences, definitions and key-point wording |
| Facts, rules and standard procedures | The specific question values and diagrams |
| Kinds of exercise and how difficulty builds | Named characters and their quoted claims |
| Scaffold and hint *types* (strategy, literacy, worked example) | The book's contexts used item by item; give a generic list of suitable contexts instead |
| Misconceptions the source targets | Section and exercise numbering, page references |
