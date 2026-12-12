# Subject Tutor

Study app helping students progressively internalize core concepts from their class materials through a structured diagnostic → gap-filling → explain-it-back loop.

## Language

**Subject**:
A school subject a student studies, such as Biology, Geography, or English.
_Avoid_: Class (ambiguous — also means the group of students or a single lesson)

**Study group**:
The students who share materials for the same **Subject** — everyone in Year 7 Biology, for example.
_Avoid_: Class, cohort

**Learning module**:
One student's personal study unit for a topic or set of **Materials** within a **Subject**. Holds ingested **Materials**, a **Concept map**, **Diagnostic** results, **Gap-filling** progress, **Mastery** states, and **Capstone** state.
_Avoid_: Course, notebook

**Material**:
A single file or note uploaded to a **Learning module**, such as a study guide, slide deck, or problem worksheet.
_Avoid_: Source (clashes with primary/secondary historical sources inside humanities content), document

**Concept map**:
The structured set of concepts, disciplinary skills, and relationships between them (such as prerequisite steps or cause-and-effect links) synthesized from a **Learning module**'s **Materials** at ingestion. Distinguishes **core** concepts (required for the **Diagnostic** and **Capstone**) from optional **enrichment** details, and records any **source notes** where uploaded **Materials** contained errors or contradictions.
_Avoid_: Knowledge graph (implies graph-database infrastructure), syllabus (implies a full-term curriculum), checklist (implies flat rote memorization)

**Mastery**:
A student's current understanding state on a single node of a **Concept map** (`unassessed`, `gap`, `practising`, `ready`, or `secure`), derived from their recorded attempts across the **Diagnostic**, **Gap-filling**, and **Capstone**.
_Avoid_: Score (refers to module-level coverage), grade

**Diagnostic**:
An adaptive assessment at the start of a **Learning module** that identifies what the student remembers and where their understanding has gaps. Begins open-ended, then narrows with targeted questions that adjust in difficulty.
_Avoid_: Quiz, test, exam

**Gap-filling**:
The structured remediation sequence that follows a **Diagnostic**: terminology review → alternate presentations of weak concepts → practice exercises → readiness check.
_Avoid_: Remediation, review (overloaded with spaced review)

**Capstone**:
The explain-it-back synthesis exercise that closes a **Learning module**. The student writes a complete explanation of the core concepts from the **Concept map** as if teaching someone who knows nothing. AI-evaluated against the module's **Concept map** and source material; model answer shown.
_Avoid_: Final, test, assessment

**Enrichment**:
Extended material (~30 minutes) offered to students who complete a **Capstone** quickly: related readings and critical-thinking exercises that push beyond the core concepts.

**BYOK (Bring Your Own Key)**:
A per-student LLM API key uploaded by a parent, allowing that student's sessions to run on a provider and model of their choice instead of the shared operator key.
_Avoid_: API key (too generic)

**Feedback report**:
A text submission from a student describing a problem, point of confusion, or suggestion about their current view or study activity. Enters the **Triage queue** in an unaddressed state until reviewed, and is not visible to the student after submission.
_Avoid_: Feedback (ambiguous with tutoring feedback given to the student), bug report, ticket

**Screen context**:
The structured text content of the key elements displayed on a student's screen when a **Feedback report** is submitted, included only with the student's consent.
_Avoid_: Screenshot (implies a visual image), telemetry, session dump

**Triage queue**:
The operator-facing queue of unaddressed **Feedback reports** awaiting review and triage.
_Avoid_: Issue tracker, backlog
