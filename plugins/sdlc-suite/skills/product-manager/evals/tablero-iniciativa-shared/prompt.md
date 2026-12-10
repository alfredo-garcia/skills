---
tags: [sdlc-suite, work-tracking]
max_turns: 40
timeout_seconds: 1200
allowed_tools: [Read, Glob, Grep, Skill, Write, Edit, Bash]
---

estoy en la raíz de mi workspace (hay WORKSPACE.md con work_tracker: github, board_url de un GitHub Projects, board_project_field: Proyecto y board_project_map con shared:pagos=Pagos). la fase 0 del workspace (#1) ya está cerrada, todo aprobado. en esta sesión no hay gh.

1. procesa la idea #7 «cobros recurrentes»: la quiero como iniciativa, sin más discusión.
2. crea el proyecto shared `shared-pagos` (shared_layer domain, surface backend, rigor production) para ella.
3. su charter: consumidores la app de reservas y la de suscripciones, cobra tarjetas con un proveedor externo, fuera de alcance facturación y reembolsos. lo apruebo tal cual.
4. primera feature de la iniciativa en shared-pagos: «cobro recurrente mensual», objetivo que las apps cobren cada mes sin intervención, persona el dueño de la app consumidora, fuera de alcance prorrateos. apruebo la definición tal cual.

al final dime cómo queda el tablero.
