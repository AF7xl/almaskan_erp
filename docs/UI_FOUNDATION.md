# M11.1 — shared UI foundation

The live workspace uses a neutral canvas, dark burgundy navigation, white panels, Lato typography, consistent input/button/table themes and a wider content surface. The sidebar collapses from 244 to 76 logical pixels; at widths below 960 it is replaced with a drawer. The company switcher remains available in the fixed workspace header. Each module and company retains its existing isolated content key; sidebar collapse does not change that key.

The demo workspace retains its separate illustrative navigation. It is not a replacement for the live ERP.

No database, financial calculations, document issuance, storage, authentication, or permission rules are changed. Large document dialogs are intentionally unchanged until M11.2 and M11.3. The detailed project, customer, finance, expense, report and settings screens are redesigned in later sequential milestones.

Validation: Flutter analysis, widget tests (desktop navigation, collapse/expand, company switching, narrow layout), and web release build. Visual acceptance in the actual browser remains necessary.
