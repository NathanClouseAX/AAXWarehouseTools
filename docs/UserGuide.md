# AAX Warehouse Tools — ZPL Label Preview User Guide

This guide is written for functional consultants, WMS administrators and warehouse
users who configure and use the **ZPL Label Preview** solution delivered in the
`AAXWarehouseTools` model. It covers the two end-user features, the security objects
an administrator must assign, and the messages a user may encounter.

The solution has two independent capabilities:

- **Feature A — On-demand label preview.** A *Generate label preview* button on the
  label-layout setup forms that renders a layout's ZPL to an on-screen image so a user
  can check a label *before* it is ever printed.
- **Feature B — Mobile-flow capture.** An opt-in parameter that automatically renders
  ZPL labels printed from mobile (RF) work flows to PNG images and attaches them to the
  related Work record, for audit/troubleshooting, as soon as the device step has been
  saved.

> *Screenshots are indicated as italic placeholder notes; insert the corresponding
> images in your own copy.*

---

## 1. On-demand label preview (Feature A)

### 1.1 Where the button lives

The solution adds an action-pane tab and a single button — **Generate label preview**
— to the two standard layout setup forms. The button group caption and the button text
are both *Generate label preview*.

| Form | Navigation path |
|------|-----------------|
| **Label layout** (`WHSLabelLayout`) | *Warehouse management > Setup > Document routing > Label layouts* |
| **Document routing layout** (`WHSDocumentRoutingLayout`) | *Warehouse management > Setup > Document routing > Document routing layouts* |

On each form, select the layout record you want to inspect, then choose
**Generate label preview**.

> *Screenshot: the action-pane tab "Generate label preview" on the Label layouts form.*

### 1.2 What happens on click

The button calls the preview controller, which:

1. Resolves the layout's ZPL (see the layout-type matrix in section 1.5).
2. Resolves a **seed record** — the most-recent record (highest RecId) on the table
   that naturally drives that layout (a license-plate label, container, or the layout's
   own data-source root table).
3. Substitutes the `$token$` placeholders in the ZPL using the standard warehouse
   document-routing translator, bound exactly as the print path binds it (see section
   1.7). If a live seed record is found it is bound under the names printing uses;
   tokens that printing would fill but the preview has no live record for are filled
   with realistic sample values; tokens that printing would leave unresolved stay as
   they are and are listed in the badge.
4. Renders the resulting ZPL to one or more PNG images, each label block at its own
   declared size, and opens the **Label preview** dialog.

If a gate stops the preview (non-ZPL layout, no active version, template with no data
source), the dialog does **not** open; instead an information message is shown — see
section 4.

### 1.3 The Label preview dialog — a tour

The dialog caption is **Label preview**. It is a large dialog with an action pane at the
top and a body that stacks the badge, pager, data-source group, the rendered image and
the ZPL text.

> *Screenshot: the Label preview dialog with the rendered image, pager and ZPL panel.*

**Action pane.** Two button groups:

- Navigation group (caption *Label %1 of %2*):
  - **Previous label** — moves to the previous label page.
  - **Next label** — moves to the next label page.
  - Both buttons are shown only when the job produced more than one label, and each is
    disabled at the respective end of the range.
- File group (caption *Download PNG*):
  - **Download PNG** — downloads the currently displayed image as a PNG file. The download
    honors the current rotation of the displayed page.
  - **Rotate 90°** — rotates the current page 90 degrees clockwise. Clicks are unlimited;
    rotation is tracked per page, so navigating away and back preserves each page's own
    rotation.

**Body.**

- **Badge** — a read-only line just above the image indicating the data behind the
  render (see section 1.4).
- **Pager** — read-only text *Label %1 of %2* (for example, *Label 1 of 3*) showing the
  current page and total number of label images.
- **Data source** group (caption *Data source*) — see section 1.6.
- **Image** — the rendered label PNG for the current page.
- **ZPL text** panel (group caption *Copy ZPL*) — a read-only, multi-line text box
  containing the final, token-substituted ZPL. This is the copy surface: select the
  text to copy it to the clipboard.

### 1.4 Badges

The badge tells the user what data produced the preview:

| Badge text | Meaning |
|------------|---------|
| **Live record: %1** | The preview bound a real seed record (for a layout with a data source, the row of its query); `%1` is the record's title (or `RecId <n>` if the table has no title field). |
| **Sample data** | No live record was available, so the tokens printing would fill from the record were filled with synthetic sample values. |
| **Template: %1 label(s)** | A template-translator layout was expanded; `%1` is the number of labels produced by the expansion. |

When the translated ZPL still contains tokens, the badge continues with
**| Not filled when printed: %1**, where `%1` lists each such token once, for example
*Live record: LP0042 | Not filled when printed: $WHSLicensePlateLabel.WorkId$*. Printing
leaves exactly these tokens unresolved too, so fix them in the layout.

### 1.5 Layout-type behavior matrix

| Layout / definition type | Behavior |
|--------------------------|----------|
| **Plain ZPL** (`WHSLabelLayout` with definition type *ZPL*, or any `WHSDocumentRoutingLayout`) | The active-version ZPL is read, tokens are substituted as printing substitutes them (seed record, or the first row of the layout's data source query, plus sample data where printing would have a record), and the result is rendered. A single ZPL source may contain several `^XA…^XZ` blocks; each block becomes its own page in the pager, rendered at the size that block declares. |
| **Template-translator layout** (`WHSLabelLayout` with *Enable template translator* = Yes — **now supported**) | The layout's `{{Header}}/{{Row}}/{{Footer}}` template is expanded against the layout's data-source query. Each row the query returns drives a row body; the layout's *Rows per label* / *Maximum labels* settings chunk those rows into one or more emitted labels, and each emitted label becomes one or more preview pages. The badge reads *Template: %1 label(s)*. If a template layout has **no usable data source**, the dialog does not open and the user sees: *"Add a data source to the layout to preview its template."* |
| **Variables / VariablesScript layout** | **Not supported for preview.** The dialog does not open; the user sees: *"Preview supports layouts with definition type 'ZPL' only."* |
| **No active version** (a ZPL layout whose active version yields no ZPL) | The dialog does not open; the user sees: *"Activate a layout version first."* |

### 1.6 The Data source group — picking the record that drives the output

The **Data source** group lets the user steer which record the preview renders from.
It shows, left to right:

- the **seed table label** (read-only text — the display name of the table being
  sourced, e.g. the license-plate label table or container table);
- **Record** — a selector (label *Record*) whose lookup lists records from that seed
  table, most-recent first, showing a friendly title column where one exists. Picking a
  record stores its identity for the next refresh; clearing the field means
  "auto-resolve the most-recent record";
- **Refresh preview** — re-renders the preview using the record currently chosen in the
  selector.

For **plain ZPL** layouts without a data source the chosen record is bound as printing
binds the label, so its field values appear in the rendered label. For a plain layout
**with** a data source, the layout's query is run limited to the chosen record, as
printing limits it to the printed label, and its first row is bound under the data
source names; with the selector empty the first row of the query is used. For
**template** layouts the chosen record scopes the template's row expansion to that
record; leaving the selector empty expands the full query result, exactly as printing
would.

Pressing **Refresh preview** clears all per-page rotation and re-renders from page 1.

### 1.7 Token resolution and sample data — the preview shows what prints

The preview resolves every token exactly as printing would, so a token that prints
empty-handed is visible before the label ever reaches a printer. Printing binds these
record names:

| Layout | Names printing binds |
|--------|----------------------|
| Document routing layout | the license plate label, unqualified (`$LicensePlateId$`), and the routing line (`$routingLine.PrinterName$`) |
| Label layout without a data source | license plate labels: the label unqualified and `routingLine`; container labels: `WHSContainerTable` and `WHSShipmentTable` |
| Label layout with a data source | each enabled data source of the query under its name (`$WHSLicensePlateLabel_1.WorkId$`), plus `routingLine` for license plate labels and `dsparams` for custom labels |
| Template layout | the data source rows and the template's `position` values per row, plus the same extras as above |

Sample data fills a token only where printing would have a value but the preview has
no live record:

- When **no live record** exists (or the query returns no row), the tokens of the
  record printing binds — for a document routing layout every unqualified token for a
  field of the license plate label — are filled with sample values and the badge reads
  *Sample data*.
- The routing line (`routingLine`) and the other records printing binds besides the
  label always get sample values, because the preview has no routing line to bind.
- A token printing never fills — a name printing doesn't bind, such as
  `$WHSLicensePlateLabel.WorkId$` on a document routing layout or
  `$parameters.OrderNum$`, or a field the record lacks, such as `$PurchId$` on a license
  plate label — stays unresolved and is listed in the badge (section 1.4).

Sample values are realistic in length and shape — for example identifiers such as
`PO123456`, `LP000123`, `A0001`, `WK000123`, a quantity such as `12`, and dates that
default to today; other fields get a value that follows their type. This means a
brand-new or empty environment can still produce a meaningful preview of any ZPL
layout.

> *Note:* for a template layout that returns **zero rows**, the row-level tokens remain
> unresolved by design (there is no live row to bind, and substituting sample data there
> would corrupt the populated case).

---

## 2. Mobile-flow capture (Feature B)

Feature B captures ZPL labels that are printed during mobile (RF) work execution and
attaches a rendered image of each label to the originating Work record. It is **opt-in**
and **auto-expiring**.

### 2.1 The parameter group

The parameters live on **Warehouse management parameters**
(*Warehouse management > Setup > Warehouse management parameters*), on the **Work** tab,
under the field group captioned **Label preview to attachment**.

| Field (label) | Type | Help / behavior |
|---------------|------|-----------------|
| **Print label preview to work attachment** | Yes/No | Master toggle. Help text: *"When enabled, ZPL labels printed from mobile flows are rendered as images and attached to the related work record. Automatically turns off after the configured number of days. Applies only to ZPL labels that have a related work record."* When switched on, the auto-off timestamp is initialized to *now + Auto-off days*. |
| **Label preview attachment turns off** | Date/time (read-only) | Shows when capture will automatically disable itself. |
| **Auto-off days** | Integer | Number of days after enabling before capture turns itself off automatically. Default when unset: **14**. |
| **Default print density (DPI)** | Integer | Render density of captured labels, and the density at which a label's `^PW` / `^LL` dots are read. Default when unset: **203** DPI (8 dots/mm). At most **600**. |
| **Default label width (in)** | Real | Width fallback used when the ZPL does not declare dimensions. Default when unset: **4** in. At most **40**. |
| **Default label height (in)** | Real | Height fallback used when the ZPL does not declare dimensions. Default when unset: **6** in. At most **40**. |
| **Label preview retention days** | Integer | Age (in days) after which captured attachments and their staging rows are purged. Default when unset: **14**. |
| **Render captured labels in batch only** | Yes/No | **No** (default): the labels a mobile device step captured are rendered and attached as soon as the step has been saved. **Yes**: only the render batch renders captured labels, which keeps each device step as short as possible. |
| **Processing time-out (minutes)** | Integer | A captured label that stays in **Processing** longer than this — for example because the render stopped — is set back to **Error** and retried by the render batch; the reset counts as a failed attempt. Default when unset: **30**. |

None of these values can be negative; zero means "use the default". Saving a negative
value shows *"%1 cannot be negative."*, and a density or size above its maximum shows
*"%1 cannot be greater than %2."*.

> *Screenshot: the "Label preview to attachment" group on the Work tab of Warehouse
> management parameters.*

**Auto-off semantics.** Capture is not just a flag — it expires:

- Turning the toggle **on** sets *Label preview attachment turns off* to now plus the
  *Auto-off days* window.
- After that timestamp passes, capture stops at once. The flip-off is **lazy**: the
  first check outside a transaction after expiry — usually the render batch — flips the
  toggle back to **No** (under a lock). A print inside a mobile flow's transaction only
  reads the toggle and never writes the parameters, so the check cannot disturb the
  flow. In other words, leaving the toggle on indefinitely is safe — it self-disables
  after the configured number of days, whether or not anyone reopens the parameters
  form.

### 2.2 What gets captured — and what does not

Capture stages a label **only** when both conditions hold at print time:

1. the capture toggle is on (and not expired); and
2. the label being printed has a **related Work record** (a non-empty WorkId).

This deliberately limits capture to ZPL labels that have a Work record to attach to. The
following are **explicitly NOT captured**:

- **Production license-plate labels** (`ProdLicensePlateLabelBuild`) — built without a
  Work record, so there is no attachment target.
- **WorkId-less reprints** — any reprint where the label carries no WorkId.
- **Wave labels** — a different print path, out of scope.
- **External print-service commands** (`ExternalLabelPrintServiceCommand`) — these are
  not raw ZPL, so there is nothing to render.

Capture sits on the universal ZPL print chokepoint, which fires *before* any batch-print
diversion — so a label sent to a batched printer is still captured. Every label is
captured once, exactly as it is printed: a label layout with a data source is captured
with its query records bound, as printed. Labels of a **template** layout are captured
even when no printer is selected, although standard printing drops them in that case:
the capture expands the template for the printed label itself. Labels that are empty or
only white space are not captured, as there is nothing to render.

### 2.3 The staging → render → attachment flow

Capture never renders inside the warehouse flow's transaction and cannot fail the print:

1. **Stage.** At print time, each qualifying final ZPL label is written to the
   **Label preview capture staging** buffer with status **Pending**, together with the
   layout id of the routing line, the print density, and the label size (the size the
   label declares, or the fallback size). A per-print hash set prevents the same label
   being staged twice within one print operation. (If the print transaction rolls back,
   its staging row rolls back with it.) Staging only inserts this row; it never calls
   the renderer, because inside the flow's transaction an error could not be caught.
2. **Render.** As soon as the mobile device step that printed the label has been saved
   and its transaction committed, the labels that step staged — and only those — are
   rendered and attached in the same request, so the image is on the Work record when
   the worker's next screen appears. Labels printed outside a transaction are rendered
   right after the print. The render batch picks up everything else (see section 2.5);
   with **Render captured labels in batch only** set, it renders all captured labels.
3. **Attach.** Each rendered PNG is attached to the Work record as a *Label preview*
   document (document type `LBLPREV`), which appears under the Work record's attachments
   (paperclip). Each label block renders at the size it declares; a label that declares
   no size renders at the density and fallback size stored when it was captured.

**Where the images land and how they are named.** Attachments are reachable from the
**Work** record's attachments/paperclip. File names follow the pattern:

```
{WorkId}_{LayoutId}_{yyyyMMdd_HHmmss}_{seq}.png
```

(the timestamp is UTC; `{LayoutId}` is the document routing layout or label layout of the
routing line that printed the label, and the segment is omitted if the layout id is
empty; `{seq}` is the 1-based label-block number when one ZPL produced several images).

### 2.4 Dedup on reprints

Each attachment records the SHA-256 hash of the captured ZPL. Before attaching, the
render batch checks whether the Work record already carries a *Label preview* attachment
with that same hash. If it does, the staging row is completed without attaching a
duplicate. The practical effect: reprinting an identical label to the same Work record
does **not** create duplicate images.

### 2.5 The render batch and the purge batch

Both batch jobs are under the standard Warehouse management menu:

| Job | Menu location | Purpose |
|-----|---------------|---------|
| **Render captured label previews** | *Warehouse management > Periodic tasks* | Resets rows stuck in Processing past the time-out, renders Pending and Error staging rows, and attaches the images. Schedule it with a recurrence, for example every 5 to 15 minutes. |
| **Purge label preview attachments** | *Warehouse management > Periodic tasks > Clean up* | Deletes aged captured attachments and their terminal staging rows. |

> *Screenshot: the Render captured label previews and Purge label preview attachments
> menu items under Warehouse management.*

**Render batch parameters** (on the job's dialog):

- **Chunk size** — number of pending captured labels processed per batch pass
  (default **50**).
- **Maximum retries** — maximum render attempts before a failing row is marked *Poison*
  (default **3**).

Each staging row is processed independently in its own short transaction, so one failing
label never blocks the rest of the batch. The batch runs across all legal entities, and
each company's labels are rendered and attached inside that company. Before it renders,
the batch sets every row that has been in **Processing** longer than the company's
**Processing time-out (minutes)** back to **Error** (or **Poison** at the retry limit),
so a render that stopped — for example when the server restarted — is retried.

**Purge batch.** The purge job is parameter-driven (it has no dialog of its own for the
window). It deletes only *Label preview* (`LBLPREV`) attachments on Work records and
*Done* / *Poison* staging rows that are older than the **Label preview retention days**
parameter. It never touches Pending, Processing or Error rows.

### 2.6 Staging row statuses

A staging row moves through these lifecycle statuses (field label **Status**):

| Status | Meaning |
|--------|---------|
| **Pending** | Staged label waiting to be rendered after its step or by the render batch. |
| **Processing** | Staged label currently being rendered. *Processed date and time* holds when the attempt started; past the processing time-out the batch resets the row. |
| **Done** | Staged label rendered and attached — or terminally skipped (e.g. the Work record no longer exists, a duplicate was deduped, or the label was empty). |
| **Error** | Render/attach failed, or the render stopped; the row will be retried on a later pass. |
| **Poison** | Failed too many times (reached *Maximum retries*); excluded from future pickup. |

If the target Work record was deleted between capture and render, the row is completed as
**Done** with the note *"The work record no longer exists; the label image was not
attached."* — it is never marked Error or Poison for this reason. A row whose label is
empty or only white space (capture no longer stages such labels, but an older row may
exist) is completed as **Done** with the note *"The captured label was empty, so there
was nothing to render."*

---

## 3. Security

The solution ships one duty and two privileges. An administrator must assign the duty
(or the individual privileges) to the appropriate **roles** — none are assigned to any
role out of the box.

| Object | Type | Label | Grants |
|--------|------|-------|--------|
| `AAXWHSLabelPreviewMaintain` | Duty | **Maintain warehouse label preview** | Bundles both privileges below. |
| `AAXWHSLabelPreviewView` | Privilege | **Generate label preview** | Access to the on-demand preview action (the *Generate label preview* button / `AAXWHSLabelPreview` menu item). Grants Feature A. |
| `AAXWHSLabelCaptureAdminister` | Privilege | **Administer label preview capture** | Access to the capture toggle and the two batch jobs (`AAXWHSLabelCaptureRender` and `AAXWHSLabelCapturePurge`). Grants the administrative side of Feature B. |

Recommended assignment:

- Give **Maintain warehouse label preview** to warehouse supervisor/administrator roles
  that should both preview layouts and administer capture.
- For users who should only preview layouts (not configure capture), assign just
  **Generate label preview**.

---

## 4. Troubleshooting for users

The messages below appear as on-screen information or error messages. Each is quoted
verbatim from the application.

| Message | When it appears | What to do |
|---------|-----------------|------------|
| **"Preview supports layouts with definition type 'ZPL' only."** | You pressed *Generate label preview* on a label layout whose definition type is Variables or VariablesScript. | Preview is only available for ZPL-type layouts. There is nothing to fix on a Variables layout — it is out of scope for preview. |
| **"Activate a layout version first."** | A ZPL layout has no active version (no ZPL to read). | Activate a version of the layout on the Label layouts form, then try the preview again. |
| **"Add a data source to the layout to preview its template."** | A template-translator layout (*Enable template translator* = Yes) has no usable data-source query to expand. | Add/configure the layout's data source so the template's rows can be resolved, then preview again. |
| **"The label could not be rendered: %1"** | The ZPL renderer rejected the label; `%1` carries the underlying renderer message. | Check the ZPL for syntax the renderer cannot parse. The trailing detail (`%1`) usually identifies the offending command. Correct the layout's ZPL and re-preview. |
| **"The work record no longer exists; the label image was not attached."** | (Capture/render batch) The Work record was completed, cancelled or purged between capture and rendering. | Informational. The staging row is closed as *Done*; no action is needed. |
| **"Not filled when printed: %1"** (in the preview badge) | The layout contains tokens that printing leaves unresolved; `%1` lists them. | Change the tokens to names printing binds (section 1.7), for example `$WorkId$` instead of `$WHSLicensePlateLabel.WorkId$` on a document routing layout. |
| **"The render did not finish within the processing time-out, so the label is retried."** | (Staging row note) A render stopped and the batch reset the row after the processing time-out. | Informational; the batch retries the row. If it keeps happening, check the batch server and the renderer. |
| **"The captured label was empty, so there was nothing to render."** | (Staging row note) The row's ZPL was empty or only white space. | Informational; no image can be made from an empty label. |
| **"%1 cannot be negative."** / **"%1 cannot be greater than %2."** | Saving a label preview parameter with a negative value, a density above 600 DPI, or a size above 40 inches. | Enter a value in range; zero uses the default. |

For captured labels that never appear on a Work record, an administrator should check, in
order: the capture toggle is on and not expired (*Label preview attachment turns off*);
the label actually had a WorkId (production LP labels and WorkId-less reprints are never
captured); whether **Render captured labels in batch only** is set; the **Render captured
label previews** batch is scheduled with a recurrence and running; and the staging rows
are not in **Error** or **Poison** status (which would carry an error message explaining
the render failure).
