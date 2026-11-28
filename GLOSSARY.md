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
One student's personal study unit for a topic or set of materials within a **Subject**. Holds ingested materials, diagnostic results, gap-filling progress, and capstone state.
_Avoid_: Course, notebook

**Diagnostic**:
An adaptive assessment at the start of a **Learning module** that identifies what the student remembers and where their understanding has gaps. Begins open-ended, then narrows with targeted questions that adjust in difficulty.
_Avoid_: Quiz, test, exam

**Gap-filling**:
The structured remediation sequence that follows a **Diagnostic**: terminology review → alternate presentations of weak concepts → practice exercises → readiness check.
_Avoid_: Remediation, review (overloaded with spaced review)

**Capstone**:
The explain-it-back synthesis exercise that closes a **Learning module**. The student writes a complete explanation of the core concepts as if teaching someone who knows nothing. AI-evaluated against source material; model answer shown.
_Avoid_: Final, test, assessment

**Enrichment**:
Extended material (~30 minutes) offered to students who complete a **Capstone** quickly: related readings and critical-thinking exercises that push beyond the core concepts.

**BYOK (Bring Your Own Key)**:
A per-student LLM API key uploaded by a parent, allowing that student's sessions to run on a provider and model of their choice instead of the shared operator key.
_Avoid_: API key (too generic)
