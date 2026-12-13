---
trigger: glob
globs: "**/*.rb, **/*.erb"
description: "Blank-line-separate sibling multiline Ruby statements (lets, blocks, calls, assignments, hashes, heredocs, constants)"
---

Between **adjacent sibling statements** at the same indentation, including class/module bodies (constants, `attr_*`, etc.), method bodies, and RSpec example groups:

- A statement is **multi-line** when its full extent occupies more than one line. An assignment is one statement, and it is multi-line when its right-hand side is. `extractor = instance_double(` does not end the statement; the statement continues through the closing `)`. The same applies to a bare multi-line call, hash, array, or `do...end` block, and to **heredocs** (`<<~SQL`, `<<-TEXT`, `%Q(...)`, etc.): a heredoc’s opening line (e.g. `JOIN = <<~SQL.squish.freeze`) looks like a finished assignment; the statement continues until the terminator. For RSpec helpers (`let`/`subject`/`before`), treat the helper as multi-line when its **body** spans multiple lines (even if the opener is compact like `let(:thing) do`).
- Any contiguous comment lines immediately preceding a statement are part of that statement’s unit (so the comment stays glued to the code it describes).
- If **either** adjacent unit is multi-line, ensure there is **at least one** blank line between the two units. If a blank line already exists (one or more), do **not** add more.
- If **both** adjacent units are single-line, keep them packed: do **not** insert blank lines between them. Packing applies only to a contiguous run of single-line units. It does **not** swallow a following multi-line sibling: several packed `let(:x) { ... }` lines still need a blank line before `let(:y) do`.

Do not insert blank lines **inside** a statement: not between arguments, not between hash entries, not immediately after `do`/`{` or before `end`/`}`, and not inside a heredoc body. A multi-line call or hash used as the right-hand side of an assignment does not split that assignment into smaller statements. It also does not make the assignment single-line. The assignment is still one multi-line sibling, so it still needs a blank line before it and after it.

```ruby
# ❌ BAD — two adjacent multiline lets still need separation
let(:b) do
  2
end
let(:c) do
  3
end

# ✅ GOOD — blank line between multiline sibling units
let(:b) do
  2
end

let(:c) do
  3
end

# ❌ BAD — packed single-line lets must still break before a multiline let
let(:student) { create(:student) }
let(:program) { create(:program) }
let(:strand) { create(:concept, lesson:, program:) }
let(:word) do
  create(:default_vocabulary_word, strand_id: strand.id)
end

# ✅ GOOD — single-line lets stay packed; blank line before let(:word) do
let(:student) { create(:student) }
let(:program) { create(:program) }
let(:strand) { create(:concept, lesson:, program:) }

let(:word) do
  create(:default_vocabulary_word, strand_id: strand.id)
end

# ❌ BAD — comment about b must not “break” glue to b
let(:a) { 1 }
# comment about b
let(:b) do
  2
end

# ✅ GOOD — blank line before the comment, but keep comment glued to b
let(:a) { 1 }

# comment about b
let(:b) do
  2
end

# ❌ BAD — sibling statement separation is required inside the block
let(:x) do
  service.call(
    a: 1,
    b: 2
  )
  other()
end

# ✅ GOOD — blank line before other()
let(:x) do
  service.call(
    a: 1,
    b: 2
  )

  other()
end

# ❌ BAD — the assignment is the multi-line sibling; the call is its right-hand side
content = Struct.new(:activity_type).new('open_ended')
extractor = instance_double(
  ActivityTimeEstimates::FeatureExtractor,
  extract: { question_count: 4 }
)
allow(FeatureExtractor).to receive(:new).and_return(extractor)

# ✅ GOOD — blank lines around the assignment, none inside the call
content = Struct.new(:activity_type).new('open_ended')

extractor = instance_double(
  ActivityTimeEstimates::FeatureExtractor,
  extract: { question_count: 4 }
)

allow(FeatureExtractor).to receive(:new).and_return(extractor)

# ✅ GOOD — nested sub-expressions do not introduce new blank-line boundaries
let(:e) do
  config = {
    parser: build_parser(
      input: doc.to_s
    )
  }
end

# ✅ GOOD — nested multi-line args inside a larger statement do not get new boundaries
let(:w) do
  expect(actual).to eq(expected(
    a: 1,
    b: 2
  ))
end

# ❌ BAD — packed single-line constants then a heredoc with no blank line
COMPLETED = 'Completed'.freeze
IN_PROGRESS = 'In Progress'.freeze
NOT_STARTED = 'Not Started'.freeze
VALID_ATTEMPTS_JOIN = <<~SQL.squish.freeze
  INNER JOIN default_vocabulary_words
    ON default_vocabulary_words.program_id = flashcard_attempts.program_id
SQL

# ✅ GOOD — single-line constants stay packed; blank line before the heredoc
COMPLETED = 'Completed'.freeze
IN_PROGRESS = 'In Progress'.freeze
NOT_STARTED = 'Not Started'.freeze

VALID_ATTEMPTS_JOIN = <<~SQL.squish.freeze
  INNER JOIN default_vocabulary_words
    ON default_vocabulary_words.program_id = flashcard_attempts.program_id
SQL
```
