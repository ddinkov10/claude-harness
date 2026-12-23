---
name: bulgarian-localization
description: Write, translate, or review Bulgarian text to a native standard. Use for any Bulgarian output, such as UI strings or a bilingual quiz bank, and for requests such as "на български" or "преведи".
---

# Bulgarian Localization

Make Bulgarian text read as if a native editor wrote it. The exemplar of tone, terminology, and typography is the `const QUIZZES_BG` bank in `~/Dinq/TEMPLE/Principles_Quiz/index.html` (read-only).

## Steps

To review existing text, start at step 2.

1. **Draft from the meaning.** Read the source sentence, set the English aside, and write the sentence that a native speaker would say. Word order carried over from English causes most defects. Address the reader with one form, ти or вие, in every string. Localize the UI details too: option letters А/Б/В/Г, keyboard hints, and labels („Ситуация“ for a scenario block).
2. **Proofread in a fresh context, whatever the length of the text.** The drafting context does not see its own calques, and one „че“ in place of „дали“ reverses the meaning of a sentence. Dispatch a subagent as a native Bulgarian editor. Give it only the extracted Bulgarian text, without the surrounding code, and [proofread-checklist.md](proofread-checklist.md), which holds the rules and the format of the findings. The step is done when the editor has reported on every string.
3. **Settle each finding.** Test each fix against the other constraints of the text, such as a length limit, before you apply it. When a fix breaks a constraint, find a shorter wording that satisfies both. The step is done when every `CERTAIN` finding is fixed and every `SUGGESTION` is applied or declined.
4. **Check the typography after the last edit.** Extract the Bulgarian text again to `bg.txt`, without the code, because `"` is a legitimate string delimiter there. The step is done when each command prints nothing:

   ```bash
   # A standalone й is a misspelled ѝ
   grep -nE '(^|[^[:alnum:]])й([^[:alnum:]]|$)' bg.txt
   # ѝ is the single character U+045D, not и with a combining accent
   python3 -c "[print(n, l, end='') for n, l in enumerate(open('bg.txt', encoding='utf-8'), 1) if 'и' + chr(0x300) in l]"
   # Bulgarian quotes are „…“ (U+201E, U+201C)
   grep -n '["”]' bg.txt
   ```

## A quiz bank

For a quiz of the skill `quiz-builder` (in the quizzes repository, `.claude/skills/quiz-builder/`), two more constraints hold:

- The Bulgarian bank mirrors the source bank: the same question count, types, correct-answer indices, and scenario presence.
- The correct option is at most 25% longer than the longest distractor.

Run `node verify.js <quiz>/index.html` from the root of that repository after every change of the text. It checks both constraints.
