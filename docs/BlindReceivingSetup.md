# AAX Warehouse Tools — Blind PO Receiving Setup Guide

This guide is for the implementer setting up **blind PO receiving**: receiving freight that arrives with no purchase order or advance notice. For day-to-day use, see the [user guide](BlindReceivingUserGuide.md). To check a deployment on a handheld, run the [device smoke test](BlindReceivingSmokeTest.md).

Blind PO receiving is set up with **profiles**. A profile decides who creates the purchase order, which items the worker can add, how lines are priced, how the bill-to customer is found and when the receipt is registered. Each mobile device menu item gets one profile, so two menu items in the same warehouse can work differently. Blind PO receiving is also switched on per warehouse. A warehouse without the setting receives exactly as it does today, and standard receiving menu items are untouched.

## 1. Prerequisites

- The `AAXWarehouseTools` package is deployed, including its `AAXBlindReceiving` model, and the database has been synchronized.
- After deployment, restart the AOS once so the new label texts load.
- Your user can maintain purchase pools, warehouses and mobile device menu items, and has the **Maintain blind receipt setup** duty (see section 11, Security).

## 2. Setup at a glance

1. Create a purchase pool for blind receipt orders — **Purchase pools**.
2. Turn blind PO receiving on for each receiving warehouse — **Warehouses**.
3. Create a blind receipt profile — **Blind receipt profiles**.
4. If the profile finds bill-to customers per vendor, map them — **Vendor bill-to customers**.
5. Create the mobile device menu item, choose how license plates work, assign the profile and add the item to the workers' menu.
6. Check the standard setup the flow reuses — approved vendor lists, put-away, receipt location, labels.
7. Optionally schedule the nightly posting batch — **Post blind receipts**.

## 3. Purchase pool

Blind receipt orders are told apart from every other purchase order by their purchase pool.

1. Go to **Procurement and sourcing > Setup > Purchase orders > Purchase pools**.
2. Create a pool, for example `BLIND` with the name *Blind receipt orders*.

Use the pool for blind receipt orders only. Profiles can share one pool, or each can have its own.

## 4. Warehouse setting

1. Go to **Warehouse management > Setup > Warehouse > Warehouses** and select the warehouse.
2. On the **Warehouse** FastTab, in the **Blind PO receiving** group, turn on **Enabled** and save.

Workers of a warehouse without the setting can't use blind receipt menu items. The warehouse also needs a **default receipt location** (see section 8).

## 5. Blind receipt profile

Go to **Warehouse management > Setup > Mobile device > Blind receipt profiles** and create a profile.

| Field | Options (default first) and meaning |
|---|---|
| **Order start** | **Created on the device:** the worker picks the vendor on the device and the device creates the order. **Created by the lead:** the lead creates an empty order in the profile's pool, and the worker enters its number. |
| **Blind receipt pool** | The pool that orders created on the device get, and that marks the lead's orders as blind receipt orders. Required. |
| **Approval handling** | Matters only when purchase order change management applies to the vendor. **Leave open for approval:** the order follows the standard approval workflow and can't be confirmed or received until it's approved. **Skip change management:** the order is created with change management off, so the worker can confirm it right away, whatever **Allow override of settings per vendor** says. Orders the lead creates are never changed: on a **Created by the lead** menu item, an order under change management is refused, so the lead creates blind receipt orders for vendors without change management. |
| **Bill-to method** | **None:** the device doesn't ask for a customer. **Fixed per vendor:** the customers mapped to the vendor in **Vendor bill-to customers** (section 6). **Line of business:** matches the vendor's customer line of business to a customer; this method needs a 3PL extension that isn't part of this package yet, and saving a profile that uses it shows a warning. |
| **Item rule** | **Approved vendor list:** only items with an effective entry for the vendor on their approved vendor list, whatever the item's own check setting. **Primary vendor:** only items whose primary vendor is the vendor. **Any item:** any item that can be purchased. With every rule the item must be warehouse-managed and not stopped for purchasing. |
| **Line pricing** | **Standard price search:** prices, discounts and charges come from trade agreements and the item, as on any purchase order line. **Zero price:** lines are added at zero price and priced later. |
| **Refuse catch weight items** | **Yes:** the device refuses catch weight items. **No:** catch weight items can be added (mixed license plate menu items only; see section 7). |
| **Registration timing** | For menu items that put each line on its own license plate. **At confirmation:** the lines are registered and put-away work is created when the worker confirms the order. **During entry:** each line is registered as soon as it's entered. |

The approved vendor list rule needs the **Approved vendor list** configuration key (under **Process Distribution**). While the key is off, a profile can't be saved with that rule, a new profile starts with **Primary vendor**, and a menu item whose profile still has the rule stops with a setup error on the device.

A vendor that has no item the item rule allows can't be used: the device refuses it with *Vendor ... has no items it's approved to supply.* With the approved vendor list rule, maintain the approved vendor lists before go-live (**Procurement and sourcing > Vendors > Approved vendor list by vendor**, or on the released product).

Saving a profile with **Leave open for approval** and **During entry** shows a warning: lines of an order that is still in Draft can't be registered until the order is approved.

A profile that a menu item uses can't be deleted.

## 6. Vendor bill-to customers

Only for profiles with the bill-to method **Fixed per vendor**.

1. Go to **Warehouse management > Setup > Mobile device > Vendor bill-to customers**.
2. Add a line per vendor and customer.

With one customer for the vendor, the device uses it without asking. With several, the worker picks one. With none, the device stops with *No bill-to customer is set up for vendor ... Contact a supervisor.* The chosen customer is stored on the order header as **Bill-to customer (mobile receipt)**.

A customer or vendor that has a mapping can't be deleted. Remove its lines here first.

## 7. Mobile device menu item

1. Go to **Warehouse management > Setup > Mobile device > Mobile device menu items** and create a menu item, with **Mode** set to **Indirect**.
2. Choose how license plates work with the **Work creation process**:

| Work creation process | License plates | Registration |
|---|---|---|
| **Mixed license plate receiving**, with **Source document line identification method** set to **Blind PO receiving** | The worker scans a license plate and builds a pallet of one or more lines, from one or more orders. | When the worker completes the license plate (**LP Complete**). The profile's registration timing doesn't apply. |
| **Blind PO receiving (license plate per line)** | Each line gets its own license plate from the license plate number sequence. The worker doesn't scan one. | Per the profile: at confirmation, or during entry. Set a **Work template** for purchase order put-away on the menu item. |

3. Set **Blind receipt profile** on the menu item.
4. Go to **Warehouse management > Setup > Mobile device > Mobile device menu** and add the menu item to the menu your receiving workers use.

The per-line process doesn't support catch weight items, whatever the profile says. Batch- and serial-tracked items are asked for their batch or serial number when the line is entered, with either registration timing, and the number is kept on the order line until registration. Items whose number group assigns the number on receipt aren't asked. A serial-tracked item is received one unit per line, and a serial number already in stock or on the order is refused. A new batch number is created when the line is entered, with the description *Entered on the mobile device for order ...*. When the line is removed, its put-away work is cancelled with unregistering, or the order is cancelled, that batch is deleted again if nothing else uses it. A batch that existed before, or whose description was changed, is never deleted.

## 8. Standard setup the flow reuses

| Setup | What the flow needs |
|---|---|
| **Approved vendor lists** | With the approved vendor list item rule, every item a vendor delivers needs an effective entry for that vendor. |
| **Change management** | See **Approval handling** in section 5. |
| **Put-away** | Blind receipts use the existing purchase order put-away work templates, location directives and work policies, unchanged. Put-away is done from the standard work list or put-away menu items. |
| **Receipt location** | Each warehouse needs a default receipt location. For the per-line process it must be license plate controlled. |
| **License plate labels** | No custom printing. To print at put-away, add a **Print** line to the put-away work template. To print at receipt with mixed license plate menu items, add a document routing rule for the menu item. |
| **Item identity (optional)** | To show the client's item number on the quantity screen of blind receipt menu items, add the menu item to **Item identity menu item settings**. It resolves for the order's vendor. See the [item identity setup guide](ItemIdentitySetup.md). |

## 9. Nightly posting (optional)

Product receipts can be posted the way they are today, by hand. The batch is for companies that want registered blind receipts posted automatically.

1. Go to **Warehouse management > Periodic tasks > Post blind receipts**.
2. Run it in batch with a nightly recurrence, in each company that uses it.

Each run:

1. **Deletes empty lines.** It deletes device-added lines that no longer have registered or received quantity, such as lines whose put-away work was cancelled. It leaves alone any order that had a line added in the last 12 hours, any unconfirmed order with nothing registered, and lines still on a license plate that isn't complete.
2. **Confirms orders.** It confirms each order it's about to post, if the order isn't confirmed yet. Orders in the pool of a **Created on the device** profile are posted only once the worker has confirmed them.
3. **Posts product receipts** for the registered quantity of each order, numbered after the order: `<PO number>-1`, then `<PO number>-2` and so on.

If an order fails, the other orders still post. The run logs the failed order and ends with an error:

> Blind receipt posting: *X* orders posted, *Y* failed, *Z* unregistered lines deleted.

## 10. Corrections

| Situation | What happens |
|---|---|
| Put-away work of a blind receipt is cancelled | With **Unregister receipt when canceling work** turned on in **Warehouse management parameters**, cancelling the work unregisters the receipt and deletes the lines the device added. |
| A receipt is unregistered another way | The line stays on the order until the nightly run deletes it, or the lead deletes it. |
| An order was confirmed but some lines didn't register | The worker can retry on the device. Otherwise receive the lines with a standard receiving menu item. |
| The product receipt is already posted | Cancel or correct the product receipt first, as standard. |

## 11. Security

| Element | Grants |
|---|---|
| Duty **Maintain blind receipt setup** | The **Blind receipt profiles** and **Vendor bill-to customers** forms. It isn't on any role; assign it to the role that sets up mobile receiving. |
| Duty **Post blind receipts** | The **Post blind receipts** batch job. It isn't on any role. |

- **Leads** create blind receipt orders with their existing purchasing access.
- **Workers** need no new access: anyone with the menu item on their mobile device menu can use it.

## 12. Adding a bill-to method

The bill-to method is pluggable. An extension model adds a method, for example **Line of business**, with a class that extends `AAXBlindReceiptBillToResolver` and carries the attribute `[AAXBlindReceiptBillToMethodAttribute(AAXBlindReceiptBillToMethod::LineOfBusiness)]`. Once that model is deployed, profiles can use the method without the warning.

## 13. Check the setup

1. Create a profile with **Created on the device**, the approved vendor list rule and a test pool. Assign it to a new per-line menu item and add the menu item to a worker's menu.
2. Add a test item to a test vendor's approved vendor list.
3. On the mobile device, open the menu item, enter the vendor, add the item with a quantity, select **Purchase order complete**, check the summary and select **Confirm**.
4. The order is confirmed, its line is on a new license plate, and put-away work for it is in the work list.
5. Try an item that isn't on the vendor's approved vendor list. The device refuses it.
