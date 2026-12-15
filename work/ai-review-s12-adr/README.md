# S12 workshop, step 4.1: AI objections to the D5 draft

The workshop sheet: "Give your ADR to an AI and ask for the three strongest objections from a senior engineer. Keep
the ones that apply to your numbers. Note them in the AI log."

- **What was sent:** `1-prompt.txt`, followed by the full text of four files as they stood at `4fae419` + `dd3ddc0`:
  `D5_adr/D5-adr.md` (draft v1), `D1_requirements/D1-requirements.md`, `D3_data_queries/D3-performance.md` and
  `D5_adr/NOTES.md`. 4,516 words; the packet's sha256 starts `19f5825cce5e1ef9`.
- **Who answered:** two models from a different family than the one that wrote the draft (the draft is Claude's), so
  the objections are not the author grading itself. `codex exec`, models `gpt-6.3-astra` and `gpt-6.2-sol`, reasoning
  effort low, read-only sandbox, no tools, no web, 2026-12-15 ~10:45.
- **Answers:** `2-answer-gpt-6.3-astra.md`, `3-answer-gpt-6.2-sol.md`, unedited.
- **What we did with them:** `D5_adr/S12-workshop.md`, step 4, and D6 entries 7 and 8.
