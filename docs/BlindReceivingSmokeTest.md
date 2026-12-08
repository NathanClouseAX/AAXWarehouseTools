# AAX Warehouse Tools — Blind PO Receiving Device Smoke Test

Run this on the client's UAT environment right after the package is deployed. It is for the implementer, working with a handheld running the **Warehouse Management** mobile app and a web client session side by side.

The automated tests drive the mobile flows in code. They don't show what only a device and a real environment show: the screen layout, the combo boxes (bill-to customer, item list, unit), the message texts and colors, which button the Enter key presses, scanned barcodes, printed labels, put-away with the standard menu items, and configuration keys. Nothing in this feature has run on a real device yet, so treat every unexpected screen as a finding, even when the order ends up right.

Plan for half a day: about an hour for test data, then roughly three hours of tests. Sections 4.A to 4.E are the core run. Sections 4.F to 4.M can be run in any order afterwards. Section 4.H switches a configuration key and is optional.

Exact message texts and UI names come from the [setup guide](BlindReceivingSetup.md) and the [user guide](BlindReceivingUserGuide.md). Where this test quotes a message, `...` stands for the order, item, vendor or other value the device fills in.

---

## 1. What you need

- A handheld with the Warehouse Management mobile app connected to the UAT environment, and a barcode scanner (built in or paired).
- A mobile device user (worker) whose **default warehouse** is the test warehouse, linked to a worker record so the order's orderer can be checked.
- A web client user with the **Maintain blind receipt setup** and **Post blind receipts** duties, plus rights to maintain purchase orders, vendors, customers, items, warehouses and mobile device menu items.
- A label printer reachable from UAT, or label capture to work attachments (Feature B) switched on as a stand-in (see 4.A step 22).
- Printed barcodes for the test vendor accounts, item numbers, the item barcode that carries a quantity, the serial numbers and four or five new license plate numbers. A sheet of Code 128 barcodes is enough.

## 2. Pre-flight checks

Run these in order. Don't continue past a failed check.

| # | Check | How to verify | If it fails |
|---|---|---|---|
| P1 | **Model deployed** | **Warehouse management > Setup > Mobile device** shows **Blind receipt profiles** and **Vendor bill-to customers**. **Warehouse management > Periodic tasks** shows **Post blind receipts**. | The package or its `AAXBlindReceiving` model isn't deployed, or your role lacks the duties (P4). Redeploy and restart the AOS. |
| P2 | **Database synchronized** | **Warehouses** form, **Warehouse** FastTab: the **Blind PO receiving** group with **Enabled** is there and saves. **Blind receipt profiles** opens and saves a new record. | A SQL error about a missing table or column means the sync didn't run for this model. Run a database synchronization. |
| P3 | **AOS restarted after deployment** | Captions read as text ("Blind receipt profiles", "Order start"), not as label IDs (`@AAXBlindReceiving:...`). | Restart the AOS. Do this before any device test: the device shows the same label IDs. |
| P4 | **Duties** | The duty **Maintain blind receipt setup** is on the role that sets up mobile receiving and **Post blind receipts** on the role that schedules the batch. Log on as a user with only that role and open both setup forms. | Neither duty is on a role by default. Assign them in **System administration > Security > Security configuration** and publish. |
| P5 | **New enum values** | On **Mobile device menu items**, **Work creation process** lists **Blind PO receiving (license plate per line)**. With **Mixed license plate receiving**, **Source document line identification method** lists **Blind PO receiving**. | Stale enum cache or a partial deployment. Restart the AOS. |
| P6 | **Menu item fields** | **Mobile device menu items**, **General** FastTab: **Blind receipt profile** shows. With the per-line process, the **Work template** field shows. | Same as P5. |
| P7 | **Purchase order fields** | Open any purchase order. The header shows **Bill-to customer (mobile receipt)** after the invoice account. **Line details > General** shows the **Blind receipt** group with **Blind receipt worker** and **Blind receipt added**. | Same as P3. |
| P8 | **Approved vendor list key** | **Procurement and sourcing > Vendors > Approved vendor list by vendor** opens. | The **Approved vendor list** configuration key (under **Process Distribution**) is off. Either turn it on or run the core tests with the **Primary vendor** item rule. |
| P9 | **Legal entity and warehouse** | Note the worker's default company and warehouse. All setup below goes in that company, and the warehouse is the one the device session runs in. | Profiles, mappings and orders are per company; orders are created for the worker's current warehouse. |

## 3. Test data

Create the data below before you start. The IDs are suggestions; write your real values in the **Your value** column and use them wherever this test names the suggestion.

### 3.1 Warehouse and pools

| Record | Setup | Your value |
|---|---|---|
| Warehouse `W` | The test warehouse. **Blind PO receiving > Enabled** = Yes. A **default receipt location** that is license plate controlled. Put-away location directives and a purchase order put-away work template that work for it. | |
| Pool `BLIND` | **Purchase pools**: *Blind receipt orders*, used by the device-created profiles. | |
| Pool `BLINDLEAD` | **Purchase pools**: *Blind receipt orders (lead)*, used by the lead-created profile only. | |

### 3.2 Vendors and customers

Every vendor the device accepts needs at least one item the item rule allows, so give each one (except `V-NOITEMS`) an approved vendor list entry for `I-PLAIN`.

| Vendor | Setup | Bill-to customers (**Vendor bill-to customers**) | Your value |
|---|---|---|---|
| `V1` | Main vendor. Approved vendor list entries for the items in 3.3. Primary vendor of `I-PLAIN`. | `C1` and `C2` | |
| `V2` | Approved for `I-PLAIN`. | `C3` only | |
| `V3` | Approved for `I-PLAIN`. | none | |
| `VCM` | Approved for `I-PLAIN`. **Change management** on (needs **Activate change management** and **Allow override of settings per vendor** in **Procurement and sourcing parameters**, and an active purchase order workflow). Only for 4.E step 7 and 4.F. | `C1` | |
| `VHOLD` | Approved for `I-PLAIN`. **On hold** = *Purchase order* or *All*. | `C1` | |
| `V-NOITEMS` | No approved vendor list entries, no items with it as primary vendor. | `C1` | |
| `V-DEL` | Throwaway vendor with no transactions, for 4.K. | `C-DEL` | |
| `C1`, `C2`, `C3` | Ordinary customers. | | |
| `C-DEL` | Throwaway customer with no transactions, for 4.K. | | |

If the client doesn't use change management, turning it on in **Procurement and sourcing parameters** affects every new purchase order in the company. Agree this with the client first, or skip 4.E step 7 and 4.F and mark them *Skipped* in the results.

### 3.3 Items

All items are warehouse-managed (storage dimension group uses warehouse management processes), have a unit sequence group with at least two units (for example `ea` and `box`) and a purchase unit, and have **SMOKE** in their product name so a search finds them all. Approved vendor list entries are for `V1` unless the table says otherwise.

| Item | Setup | Your value |
|---|---|---|
| `I-PLAIN` | Plain item. Approved for every vendor in 3.2 except `V-NOITEMS`. Primary vendor `V1`. A barcode (**Item - bar code**) that carries a quantity, for example 6 `ea`. | |
| `I-VARIANT` | Product master with two product dimensions (for example size and color), a few released variants. Approved for `V1`. | |
| `I-BATCH` | Batch-tracked. Batch number group doesn't assign the number on receipt. One existing batch `EXISTB` for the item. | |
| `I-SERIAL` | Serial-tracked, serial captured at receipt. Serial number group doesn't assign the number on receipt. One unit on hand with serial `SN-STOCK`. | |
| `I-NOTAVL` | No approved vendor list entry for `V1`. Primary vendor blank or another vendor. | |
| `I-EXPIRED` | Approved vendor list entry for `V1` that ended yesterday. | |
| `I-FUTURE` | Approved vendor list entry for `V1` that starts tomorrow. | |
| `I-STOPPED` | Approved for `V1`, **Stopped** for purchasing in the default order settings. | |
| `I-NONWHS` | Not warehouse-managed. Approved for `V1`. | |
| `I-CW` | Catch weight item, warehouse-managed. Approved for `V1`. | |

### 3.4 Profiles

**Warehouse management > Setup > Mobile device > Blind receipt profiles**

| Profile | Order start | Pool | Approval handling | Bill-to method | Item rule | Line pricing | Refuse catch weight items | Registration timing |
|---|---|---|---|---|---|---|---|---|
| `P-CONF` | Created on the device | `BLIND` | Leave open for approval | Fixed per vendor | Approved vendor list | Standard price search | Yes | At confirmation |
| `P-ENTRY` | Created on the device | `BLIND` | Skip change management | Fixed per vendor | Approved vendor list | Zero price | Yes | During entry |
| `P-PALLET` | Created on the device | `BLIND` | Leave open for approval | Fixed per vendor | Approved vendor list | Standard price search | No | At confirmation |
| `P-LEAD` | Created by the lead | `BLINDLEAD` | Leave open for approval | None | Approved vendor list | Standard price search | Yes | At confirmation |

### 3.5 Mobile device menu items

All with **Mode** = **Indirect**, added to the worker's **Mobile device menu**. Give each a distinct **Title** so the device shows which one is open.

| Menu item | Work creation process | Other setup | Profile |
|---|---|---|---|
| `BR-CONF` | Blind PO receiving (license plate per line) | **Work template**: purchase order put-away template with a **Print** line for the license plate label | `P-CONF` |
| `BR-ENTRY` | Blind PO receiving (license plate per line) | **Work template**: same as above | `P-ENTRY` |
| `BR-PALLET` | Mixed license plate receiving | **Source document line identification method** = Blind PO receiving | `P-PALLET` |
| `BR-LEAD` | Blind PO receiving (license plate per line) | **Work template**: same as above | `P-LEAD` |

You also need the standard put-away menu item the client uses for purchase put-away, and **License plate inquiry** (or any menu item that scans a license plate) to check printed labels.

## 4. Tests

Each step gives what to do and, after the arrow, what you should see. Unless a step says otherwise, a message shows at the top of the screen in red for an error and green for a success, and the screen keeps what you entered.

### 4.A Per-line menu item, registration at confirmation (`BR-CONF`)

Vendor and customer

1. Open `BR-CONF`. → The menu item title, a **Vendor** field, and the buttons **OK**, **Resume order** and **Cancel**. The cursor is in **Vendor**.
2. Type `XXXX` and press Enter. → *Vendor XXXX doesn't exist. Check the vendor account or contact a supervisor.* Still on the vendor screen.
3. Enter `VHOLD`. → The standard on-hold message for the vendor. No order is created.
4. Enter `V3`. → *No bill-to customer is set up for vendor V3. Contact a supervisor.*
5. Scan the `V1` barcode. → Customer screen: **Vendor** `V1` read-only, *Pick the bill-to customer for vendor V1.*, one line per customer (`C1 - <name>`, `C2 - <name>`), and a **Bill-to customer** combo box with `C1` preselected. Buttons **OK** (Enter), **Back**, **Cancel**.
6. Select **Back**. → The vendor screen again.
7. Enter `V1`, open the combo box, pick `C2`, select **OK**. → Green *Purchase order ... is created for vendor V1.* The screen shows **Purchase order** and **Vendor** read-only, an **Item** field, and **OK**, **Change vendor**, **Cancel**. Write down the order number (`PO-A0`).
8. Select **Change vendor**. → The vendor screen. In the web client, `PO-A0` no longer exists.
9. Enter `V2`. → No customer screen: the order is created at once (`C3` is the only customer). Write down the number (`PO-A1`).
10. Select **Change vendor**, enter `V1`, leave `C1` preselected and press Enter. → New order created. Write down the number (`PO-A`). In the web client, `PO-A1` no longer exists either.

Lines

11. Type `smoke` (part of the name, not an item number) and press Enter. → *Items matching smoke. Pick one.*, one line per allowed item (`<item> - <name>`), and an **Item** combo box with the first item preselected. The list holds `I-PLAIN`, `I-VARIANT`, `I-BATCH`, `I-SERIAL`, and not `I-NOTAVL`, `I-EXPIRED`, `I-FUTURE`, `I-STOPPED`, `I-NONWHS` or `I-CW`.
12. Select **Back**. → The item screen. Type `smoke` again and pick `I-PLAIN` from the combo box (not the preselected entry if it isn't `I-PLAIN`), **OK**. → Quantity screen: order header, **Item** `I-PLAIN` read-only with its description, **Quantity**, a **Unit** combo box set to the purchase unit and listing the item's units, **OK**, **Back**.
13. Enter quantity `0`, **OK**. → The standard "quantity must be greater than zero" message.
14. Enter `5`, pick the other unit in **Unit**, **OK**. → Green *Line 1 is added: I-PLAIN, 5 <unit>.* The item screen now has **Show list** and **Purchase order complete**; **Change vendor** is gone.
15. Scan the `I-PLAIN` barcode that carries a quantity. → Quantity screen with the barcode's quantity and unit filled in. **OK**. → *Line 2 is added: ...*
16. Scan `I-VARIANT`. → Product dimension screen with one field per dimension. Enter a combination that isn't released, **OK**. → *Item I-VARIANT has no product variant with these dimensions.* Enter a released one. → Quantity screen showing the dimensions read-only. Enter `3`, **OK**. → *Line 3 is added: ...*
17. Scan `I-NOTAVL`. → *Item I-NOTAVL isn't on the approved vendor list for vendor V1. Set it aside and ask a supervisor.* Still on the item screen, the **Item** field is empty.
18. Add `I-PLAIN` quantity 1 as line 4.

Show list

19. Select **Show list**. → *Lines of purchase order PO-A*, one line per order line (`Line 1: I-PLAIN <name>, 5 <unit>`; line 3 shows its dimensions on a second row), then **Line to change**, **New quantity (0 removes the line)**, **OK**, **Back**.
    - Line `1`, quantity `7`. → *Line 1 is now 7 <unit>.* The list shows the new quantity.
    - Line `4`, quantity `0`. → *Line 4 is removed.* The line is gone from the list.
    - Line `99`, quantity `1`. → *Line 99 isn't on purchase order PO-A.*
    - Leave **Line to change** empty, **OK**. → Back on the item screen.

Summary, Cancel and Resume

20. Select **Purchase order complete**. → *Check values, then confirm*, *Purchase order PO-A, vendor V1 <name>*, *Bill-to customer C1 <name>*, the three lines, and the buttons **Confirm**, **Back**, **Cancel order**.
    - Press the Enter key (not a button). → **Back** runs: you're on the item screen and the order isn't confirmed. Enter must never confirm an order.
21. Select **Cancel** (the app's cancel). → The main menu. Open `BR-CONF` again. → The vendor screen. Select **Resume order**. → **Purchase order** field with **OK**, **Back**, **Cancel**. Enter `PO-A`. → *Continuing purchase order PO-A.* and the item screen with **Show list** and **Purchase order complete**.
22. In the web client, open `PO-A` before confirming. → Pool `BLIND`, warehouse `W`, **Bill-to customer (mobile receipt)** = `C1`, orderer = the worker, status *Open order*, approval status *Approved*, not confirmed. Each line has **Blind receipt worker** and **Blind receipt added** filled in and a price from the trade agreements (Standard price search). No line 4.

Confirm, put-away and label

23. **Purchase order complete** > **Confirm**. → Green *Purchase order PO-A is confirmed and registered. Put the goods away from the work list.* Buttons **New order** (Enter) and **Cancel**.
24. In the web client: `PO-A` is confirmed, its lines are registered, and **All work** shows open put-away work for each line, each on its own new license plate at the default receipt location.
25. On the device, open the standard put-away menu item and put away one of the plates. → The put location comes from the location directives. At the **Print** line of the work template, the license plate label prints. (No printer: turn on **Print label preview to work attachment** in **Warehouse management parameters** before this step; the label then shows as an attachment on the work.)
26. Scan the printed label's barcode in **License plate inquiry**. → The plate is found with the item and quantity.
27. Back in `BR-CONF`, select **New order**. → The empty vendor screen.

Cancel order

28. Create an order for `V1` with one `I-PLAIN` line. **Purchase order complete** > **Cancel order**. → *Purchase order ... is cancelled.* and the vendor screen. In the web client the order no longer exists.

### 4.B Per-line menu item, registration during entry (`BR-ENTRY`)

1. Open `BR-ENTRY`, enter `V1`, pick `C2`. → Order created (`PO-B`).
2. Add `I-PLAIN` quantity 2. → Green *Line 1 is added and registered on license plate ...*. Write down the plate.
3. In the web client, before confirming: line 1 is registered and its put-away work is open on that plate. The line price is zero (Zero price).
4. **Show list**, line `1`, quantity `5`. → *Line 1 is registered or wasn't added on the device, so it can't be changed here. Contact a supervisor.* Same with quantity `0`.
5. Add `I-VARIANT` quantity 1. → Registered on a second new plate.
6. **Purchase order complete** > **Confirm**. → *Purchase order PO-B is confirmed.* (without "and registered"). **New order** is the Enter default.
7. Put away the first plate with the standard put-away menu item. → As in 4.A steps 25 and 26.
8. Optional correction check: with **Unregister receipt when canceling work** on in **Warehouse management parameters**, cancel the second plate's put-away work in the web client. → The receipt is unregistered and line 2 is deleted from `PO-B`.

### 4.C Batch and serial numbers on per-line menu items

At confirmation (`BR-CONF`)

1. New order for `V1`. Scan `I-BATCH`, quantity 10, **OK**. → Tracking screen: item, **Quantity** `10 <unit>` read-only, **Batch number**, **OK**, **Back**.
2. **OK** with **Batch number** empty. → *Enter the batch number.*
3. Enter a new batch `NEWB1`. → *Line 1 is added: ...* In the web client, batch `NEWB1` exists for `I-BATCH` and line 1 carries it.
4. Add `I-BATCH` quantity 5 with existing batch `EXISTB`. → Line 2 added.
5. Add `I-BATCH` quantity 2 with new batch `NEWB2`. → Line 3 added.
6. **Show list**: line `1`, quantity `0`. → *Line 1 is removed.* In the web client, batch `NEWB1` is deleted.
7. **Show list**: line `2`, quantity `0`. → *Line 2 is removed.* Batch `EXISTB` still exists.
8. **Purchase order complete** > **Cancel order**. → Order cancelled. Batch `NEWB2` is deleted.
9. New order for `V1`. Scan `I-SERIAL`, quantity 2. → *Item I-SERIAL has serial numbers. Receive one unit per line.*
10. Quantity 1. → Tracking screen with **Serial number**. **OK** empty. → *Enter the serial number.*
11. Enter `SN-STOCK`. → *Serial number SN-STOCK of item I-SERIAL is already in inventory or entered on another line.*
12. Enter `SN-NEW1`. → Line added.
13. Add `I-SERIAL` again with `SN-NEW1`. → The same "already in inventory or on another line" message. Enter `SN-NEW2`. → Line added.
14. **Show list**: the `SN-NEW1` line, quantity `2`. → *Item I-SERIAL has serial numbers. Receive one unit per line.*
15. Add `I-BATCH` with new batch `NEWB3`. **Confirm**. → Confirmed and registered. In the web client each plate holds its line with the batch or serial number entered.

During entry (`BR-ENTRY`)

16. New order for `V1`. Add `I-BATCH` with new batch `NEWB4`. → *Line 1 is added and registered on license plate ...*. The plate holds `NEWB4`.
17. **Show list**, line `1`, quantity `0`. → *Line 1 is registered or wasn't added on the device, so it can't be changed here. Contact a supervisor.* (Lines register at once during entry, so batch clean-up on removal doesn't apply here.)
18. Add `I-SERIAL` with `SN-NEW2` (registered in step 15). → The "already in inventory or on another line" message. Enter `SN-NEW3`. → Registered on its own plate.
19. **Confirm**. → *Purchase order ... is confirmed.*

### 4.D Pallet menu item, orders created on the device (`BR-PALLET`)

1. Open `BR-PALLET`. → The standard license plate prompt.
2. Scan a new plate `LP-1`. → Vendor screen: the plate in the header, **Vendor**, **OK**, **Resume order**, **Cancel**.
3. Enter `V1`, pick `C1`. → *Purchase order ... is created for vendor V1.* (`PO-D`) and the item prompt with the plate and the order. **Change vendor** shows; the standard button that changes the purchase order doesn't.
4. Type `smoke`. → The item list as in 4.A step 11. Pick `I-PLAIN`. → Quantity screen with the plate, order, item and description, **Quantity**, the unit and **OK**. Enter 4, **OK**. → Back on the item prompt for the next item, now with **Purchase order complete** and without **Change vendor**.
5. Add `I-VARIANT` with its dimensions, quantity 2.
6. Scan `I-NOTAVL`. → *Item I-NOTAVL isn't on the approved vendor list for vendor V1. Set it aside and ask a supervisor.*
7. Use the pallet's list button and modify the `I-PLAIN` line to 6. → In the web client the `PO-D` line for `I-PLAIN` is now 6.
8. Select **LP Complete**. → *The license plate is complete. Continuing purchase order PO-D.* and the prompt for the next plate, with the order shown and **Purchase order complete**. (If the menu item runs put-away right after the plate, the put-away screens come first and this message after them.) In the web client, `LP-1` is registered with put-away work.
9. Scan `LP-2`, add `I-PLAIN` quantity 1 to `PO-D`.
10. **Purchase order complete**. → The summary lists the lines of both plates. Select **Cancel order**. → *Purchase order PO-D still has items on license plate LP-2. Set their quantity to 0 with Show list first.*
11. Select **Confirm**. → *Purchase order PO-D is confirmed.* and the vendor screen, still on `LP-2`.
12. Enter `V2`. → Order `PO-E` created for `C3`. Add `I-PLAIN` quantity 2 on `LP-2`.
13. **LP Complete**. → The device returns to the vendor screen (the plate held two orders), not to an order.
14. In the web client, `LP-2`'s put-away work holds lines of `PO-D` and `PO-E`. `PO-D` is confirmed, `PO-E` isn't.
15. **Resume order**, `PO-E`. → *Continuing purchase order PO-E.* **Purchase order complete** > **Confirm**.
16. Serial on a pallet: new plate `LP-3`, new order for `V1`, scan `I-SERIAL`. At the serial number, enter `SN-STOCK`. → *Serial number SN-STOCK of item I-SERIAL is already in inventory or entered on another line.* Enter `SN-NEW3` (registered in 4.C). → Same message. Enter `SN-P1`. → Accepted.
17. Add `I-SERIAL` again on `LP-3` with `SN-P1`. → Same message (it is on the open plate). Enter `SN-P2`. → Accepted.
18. Batch on a pallet: add `I-BATCH` with a new batch `NEWB5`. → Accepted (a new batch doesn't have to exist).
19. **LP Complete**, then **Purchase order complete** > **Confirm**. Put away `LP-1` with the standard put-away menu item. → Normal put-away.

### 4.E Lead-created menu item (`BR-LEAD`)

1. In the web client, as the lead, create a purchase order for `V1`, warehouse `W`, pool `BLINDLEAD`, with no lines (`PO-L`).
2. Open `BR-LEAD`. → **Purchase order** field, **OK**, **Cancel**. No vendor screen and no **Resume order**.
3. Enter `NOPE`. → *Purchase order NOPE doesn't exist. Ask the lead for the order number.*
4. Enter `PO-A` (pool `BLIND`). → *Purchase order PO-A isn't a blind receipt order. Ask the lead.* Enter an order for another warehouse in pool `BLINDLEAD`. → *Purchase order ... is for warehouse ..., not warehouse W. Ask the lead.*
5. Enter `PO-L`. → *Continuing purchase order PO-L.* and the item screen, without **Change vendor**.
6. Add `I-PLAIN` quantity 3. **Purchase order complete**. → The summary has no bill-to customer line. **Confirm**. → Confirmed and registered. **New order**. → The **Purchase order** field again.
7. Change management: as the lead, create `PO-LCM` for `VCM` in `BLINDLEAD`. Enter it on the device. → *Purchase order PO-LCM is under change management, so it can't be received blind. Ask the lead to create it for a vendor without change management.* The order number is asked for again; the order is unchanged. Repeat after approving `PO-LCM` in the web client. → The same message. Repeat both on `BR-PALLET` if it uses a lead-created profile.

### 4.F Approval handling (vendor `VCM` with change management)

1. `BR-CONF` (`P-CONF`, **Leave open for approval**): enter `VCM`, pick or accept the customer. → Order created (`PO-F`). Add `I-PLAIN` quantity 1.
2. **Purchase order complete** > **Confirm**. → *Purchase order PO-F must be approved through change management before it can be confirmed. The order stays open. Contact a supervisor.* Still on the summary.
3. In the web client, `PO-F` has change management on and approval status *Draft*. Submit it to the workflow and approve it.
4. On the device, **Resume order** `PO-F` > **Purchase order complete** > **Confirm**. → Confirmed and registered.
5. Edit `P-ENTRY`: **Approval handling** = **Leave open for approval**, save. → Warning *Profile P-ENTRY leaves orders under change management in Draft. Lines of a Draft order can't be received during entry until the order is approved. Choose Skip change management if workers receive while entering lines.*
6. `BR-ENTRY`: enter `VCM`, add `I-PLAIN`. → *Purchase order ... can't be received while its approval status is Draft. Ask the lead.* The line isn't added (check in the web client).
7. Set `P-ENTRY` back to **Skip change management**. On the device, select **Cancel**, open `BR-ENTRY` again and enter `VCM`. → Order created. In the web client its header has change management off and approval status *Approved*.
8. Add `I-PLAIN`. → Registered on a new plate. **Confirm**. → Confirmed.

### 4.G Item rules

Edit `P-CONF` between the parts below and start a new order on the device after each change.

Approved vendor list (as configured)

1. Order for `V1`: `I-PLAIN` is accepted; `I-NOTAVL`, `I-EXPIRED` and `I-FUTURE` are each refused with *Item ... isn't on the approved vendor list for vendor V1. Set it aside and ask a supervisor.*
2. `I-STOPPED`. → *Item I-STOPPED is stopped for purchasing. Set it aside and ask a supervisor.* `I-NONWHS`. → *Item I-NONWHS doesn't use warehouse management processes. Set it aside and ask a supervisor.*
3. Enter vendor `V-NOITEMS`. → *Vendor V-NOITEMS has no items it's approved to supply. Contact a supervisor.*

Primary vendor

4. Set **Item rule** = **Primary vendor**. Order for `V1`: `I-PLAIN` is accepted. `I-NOTAVL`. → *Item I-NOTAVL doesn't belong to vendor V1, the vendor on this order. Set it aside and ask the lead.* The `smoke` search lists only items whose primary vendor is `V1`.

Any item

5. Set **Item rule** = **Any item**. Order for `V1`: `I-NOTAVL` and `I-EXPIRED` are accepted; `I-STOPPED` and `I-NONWHS` are still refused as in step 2. Vendor `V-NOITEMS` is now accepted.
6. Set **Item rule** back to **Approved vendor list**.

### 4.H Approved vendor list configuration key off (optional, destructive)

This switches a configuration key, which needs maintenance mode and affects the whole environment. Agree it with the client, run it last, and switch the key back on before you hand the environment back.

1. Leave an unconfirmed `BR-CONF` order with one line open (`PO-H`).
2. Put the environment in maintenance mode (Lifecycle Services or the Power Platform admin center). Open the configuration keys form under **System administration > Setup**, clear **Process Distribution > Approved vendor list**, save, and end maintenance mode.
3. Device, `BR-CONF`: enter `V1`. → *Blind receipt profile P-CONF uses the approved vendor list item rule, but the approved vendor list is turned off. Contact a supervisor.*
4. **Resume order** `PO-H`, scan `I-PLAIN`. → The same setup message.
5. Web client: open `P-CONF` and save it. → *Profile P-CONF can't use the Approved vendor list item rule because the Approved vendor list configuration key (under Process Distribution) is off. Turn the configuration key on, or choose another item rule.*
6. Create a new profile. → **Item rule** starts at **Primary vendor**. Discard it.
7. Switch the key back on the same way. Run 4.A steps 7, 14 and 23 once more. → They pass.

### 4.I Bill-to methods

1. **Fixed per vendor** with several, one and no customers is covered by 4.A steps 4, 5, 7 and 9.
2. Put `C2` on hold with **All**. Order for `V1`. → No customer screen; the order is created for `C1`. Take `C2` off hold.
3. Set `P-CONF` **Bill-to method** = **None**. Order for `V3`. → Created without a customer screen. The summary has no bill-to customer line, and the order header's **Bill-to customer (mobile receipt)** is empty.
4. Set **Bill-to method** = **Line of business** and save. → Warning *Bill-to method Line of business isn't available. Orders can't be created on the device with profile P-CONF until an extension provides the method or you pick another one.*
5. Device: enter `V1`. → *The bill-to method of blind receipt profile P-CONF isn't available. Contact a supervisor.*
6. Set **Bill-to method** back to **Fixed per vendor**.

### 4.J Catch weight

1. `BR-CONF` (**Refuse catch weight items** = Yes): scan `I-CW`. → *Item I-CW is a catch weight item. Blind PO receiving can't receive it. Ask the lead.* It isn't in the `smoke` list.
2. Set `P-CONF` **Refuse catch weight items** = No. Scan `I-CW`. → *Item I-CW is a catch weight item. Receive it with a mixed license plate menu item.* Set it back to Yes.
3. `BR-PALLET` (`P-PALLET`, No): add `I-CW`. → The quantity screen also asks for the weight. Enter it, **OK**, **LP Complete**. → Registered with the weight.
4. Set `P-PALLET` **Refuse catch weight items** = Yes. Scan `I-CW` on a new order. → *Item I-CW is a catch weight item. Blind PO receiving can't receive it. Ask the lead.* Set it back to No.

### 4.K Delete protection and setup errors

1. Delete customer `C-DEL` in **All customers**. → Refused; the message names **Vendor bill-to customers**. Delete vendor `V-DEL`. → Refused the same way.
2. Remove the `V-DEL`/`C-DEL` line in **Vendor bill-to customers**. Delete both again. → Deleted.
3. Delete profile `P-CONF`. → *Blind receipt profile P-CONF is used by mobile device menu item BR-CONF. Remove it from the menu item before you delete the profile.*
4. Copy `BR-CONF` to `BR-NOPROFILE` without a profile and add it to the worker's menu. Open it. → *Mobile device menu item BR-NOPROFILE has no blind receipt profile. Ask a supervisor to set the profile on the menu item.* Remove the copy.
5. Turn **Blind PO receiving > Enabled** off on `W`. `BR-CONF`, enter `V1`. → *Blind PO receiving isn't enabled for warehouse W.* Turn it back on.

### 4.L Nightly posting (optional)

1. Make sure there is at least one confirmed order with registered lines (`PO-A`), one unconfirmed device-created order with a registered line (from 4.B, if you didn't confirm one; otherwise create one on `BR-ENTRY` and leave it unconfirmed) and one lead order (`PO-L`).
2. Run **Warehouse management > Periodic tasks > Post blind receipts** once (in batch, or directly).
3. → `PO-A` and `PO-L` have product receipts numbered `PO-A-1` and `PO-L-1` for the registered quantity. The unconfirmed device-created order isn't posted. The run ends with *Blind receipt posting: X orders posted, Y failed, Z unregistered lines deleted.*
4. Run it again. → Nothing is posted twice.
5. Schedule it with a nightly recurrence if the client wants it.

### 4.M Labels at receipt on pallet menu items

1. In **Document routing**, add a rule for the license plate label on purchase order receipts, restricted to menu item `BR-PALLET`, with a printer.
2. `BR-PALLET`: new plate, new order for `V1`, one `I-PLAIN` line, **LP Complete**. → The license plate label prints when the plate is completed.
3. Scan the label in **License plate inquiry**. → The plate is found.
4. Confirm the order.

## 5. Results and sign-off

| Test | Area | Result (Pass / Fail / Skipped) | Notes, defect number |
|---|---|---|---|
| P1–P9 | Pre-flight checks | | |
| 4.A | Per-line at confirmation: vendor, customer combo, item list, quantity and unit, Show list, summary, Enter key, Resume, confirm, put-away, label | | |
| 4.B | Per-line during entry | | |
| 4.C | Batch and serial on per-line, both timings; batch clean-up; duplicate serial | | |
| 4.D | Pallet: plates, LP Complete return, two orders on one plate, serial and batch | | |
| 4.E | Lead-created orders, refusal under change management | | |
| 4.F | Approval handling | | |
| 4.G | Item rules | | |
| 4.H | Approved vendor list key off (optional) | | |
| 4.I | Bill-to methods | | |
| 4.J | Catch weight | | |
| 4.K | Delete protection and setup errors | | |
| 4.L | Nightly posting (optional) | | |
| 4.M | Labels at receipt on pallets | | |

| | |
|---|---|
| Environment URL | |
| Package / model version | |
| Mobile app version and device model | |
| Tested by, date | |
| Accepted by (client), date | |

## 6. Troubleshooting

| Symptom | Likely cause | Fix |
|---|---|---|
| Device or forms show `@AAXBlindReceiving:...` instead of text | AOS not restarted after deployment | Restart the AOS (P3). |
| **Blind receipt profiles** or **Vendor bill-to customers** missing from the menu | Model not deployed, or the user lacks **Maintain blind receipt setup** | P1, P4. |
| *Mobile device menu item ... has no blind receipt profile.* | **Blind receipt profile** is empty on the menu item | Set it (3.5). |
| *Blind PO receiving isn't enabled for warehouse ...* | Warehouse setting off, or the worker's session runs in another warehouse | Turn on **Enabled** on that warehouse, or check the worker's default warehouse (P9). |
| *Vendor ... has no items it's approved to supply.* for a vendor that should work | No approved vendor list entry effective today, or every listed item is stopped, not warehouse-managed or catch weight with refusal on | Check the entries' dates and the items (3.3). |
| *No bill-to customer is set up for vendor ...* though a mapping exists | The mapped customer is on hold with **All** | Take the customer off hold or map another one. |
| An expected item is missing from the item list | Not allowed by the item rule, entry dates, stopped, not warehouse-managed, catch weight refused, name not in the worker's, the company's or the system language, or more than 20 matches | Type a longer search text, or check the item. |
| The customer or item combo box always uses the first entry | The app didn't send the choice back | Record the app version and device model; report it as a defect. |
| Unit combo box empty, or a unit error on **OK** | The item has no unit sequence group, or the unit isn't in it | Fix the item's warehouse unit sequence group. |
| Enter on the summary confirms the order | **Back** should be the Enter default | Defect: report with a screenshot. |
| Confirm shows *... must be approved through change management ...* | Change management applies and the profile leaves orders open | Approve the order (4.F) or use **Skip change management**. |
| Confirm shows another error and the order stays open | The standard confirmation failed (for example a missing price, dimension or posting setup) | Fix it in the web client; the worker resumes and confirms again. |
| *Warehouse ... has no default receipt location.* / *isn't license plate controlled* | Warehouse receipt location setup | Set a license plate controlled default receipt location. |
| Order confirmed but no put-away work | No **Work template** on a per-line menu item, or the template or location directives don't match | Set the template (3.5) and check its query and the directives. Then **Retry registration** on the device. |
| No label printed at put-away | No **Print** line on the work template, or no printer routed | Add the line and routing. Feature B capture can stand in for a printer. |
| No label printed at **LP Complete** on a pallet | No document routing rule for the menu item | 4.M step 1. |
| After **LP Complete** the device goes to the vendor screen, not back to the order | Expected when the plate held several orders, the order is already confirmed, or the profile is lead-created | Use **Resume order**. |
| An empty order stays after **Change vendor** | **Change vendor** deletes the order only while it has no lines; the device shows the reason when it can't | Check the order's lines in the web client; delete it there if it's really empty. |
| A serial number is refused that isn't in stock | It's on another line of the same order or on the open plate, or registered on another order | Scan the right serial number. |
| A new batch is still there after the line was removed or the order cancelled | The batch existed before, is used elsewhere, or the line was registered | Expected; otherwise report it with the batch number and order. |
| *Blind receipt profile ... uses the approved vendor list item rule, but the approved vendor list is turned off.* | Configuration key off | Turn it on, or change the profile's item rule. |
| **Post blind receipts** posts nothing for an order | Device-created order not confirmed, or nothing registered | Confirm the order; check the batch log for failures. |

## 7. What to include in a failure report

- Environment URL, legal entity, the worker's warehouse, and the deployed package version.
- The **Menu item name**, its work creation process, and a screenshot of its profile.
- The step number from this test, what you did, and what the device showed (photo or screenshot of the whole screen, including the buttons).
- The purchase order number, and screenshots of its header and lines in the web client.
- For combo box or Enter key problems: the mobile app version and the device model.
