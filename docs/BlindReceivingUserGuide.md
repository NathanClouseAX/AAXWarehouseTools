# AAX Warehouse Tools — Blind PO Receiving User Guide

This guide is for the people who receive freight that arrives with no purchase order or advance notice: the **warehouse workers** who receive it on the mobile app, and the **lead or supervisor** who helps when the device stops. For first-time setup, start with the [setup guide](BlindReceivingSetup.md).

## 1. How it works

Your administrator sets each blind receiving menu item up one of these ways:

- **Who creates the order.** Either you create the purchase order on the device by picking the vendor, or the lead creates an empty order and gives you its number.
- **License plates.** Either you scan a license plate and build a pallet, or the device gives each line its own license plate.
- **When the receipt is registered.** With one license plate per line: when you confirm the order, or as soon as you enter each line.

In every case you identify each item as it comes off the truck, enter its quantity, review the order and confirm it. The confirmed order is then put away with the standard put-away work.

## 2. Create the order on the device

1. Open the menu item.
2. **License plate** (pallet menu items only). Scan or enter the pallet's license plate.
3. **Vendor.** Scan, type or look up the vendor. The device refuses a vendor that is on hold, unknown, or has no items it may supply.
4. **Customer.** If the vendor bills more than one customer, pick the customer. If the vendor has one, the device uses it without asking. If none is set up, the device tells you to contact a supervisor.
5. The device creates the order and shows its number.

To continue an order you started earlier, select **Resume order** on the vendor screen and enter the order number.

If the lead created the order instead, enter the order number the lead gave you in place of steps 3 to 5.

## 3. Add lines

1. **Item.** Scan the item. Without a barcode, type part of the item number or name: the device lists the items you're allowed to receive for this vendor, and you pick one. An item that isn't allowed for the vendor is refused; set it aside and ask a supervisor.
2. **Dimensions.** If the item has product dimensions, such as size or color, enter them.
3. **Quantity and unit.** The unit is the purchase unit by default. Batch or serial number screens appear when the item needs them. A serial-numbered item is one unit per line.
4. **OK.** The device adds a line to the order. With one license plate per line, registering during entry, it also shows the line's new license plate.

Repeat for each item. The same item can be on several lines.

| Button | What it does |
|---|---|
| **Show list** | Lists the lines. To change one, enter its number in **Line to change** and the quantity in **New quantity**; quantity 0 removes the line. |
| **Change vendor** | Starts over with another vendor. Only before the first line is added; the empty order is deleted. |
| **Purchase order complete** | Opens the summary. |

## 4. Review and confirm

**Purchase order complete** shows the summary: the order number, vendor, customer and every line with its item, dimensions, quantity and unit. **Confirm** appears only when the order has lines.

| Button | What it does |
|---|---|
| **Confirm** | Confirms the order. With one license plate per line registering at confirmation, the device then registers every line, each on its own license plate, and creates their put-away work. |
| **Back** | Returns to adding lines. |
| **Cancel order** | Deletes the order. Only while it's unconfirmed and nothing on it is registered. |

If confirmation fails, the device shows the error and the order stays open. Contact a supervisor, who can correct it or finish it in the web client. If an order needs approval first, the device says so.

If registration fails for some lines after confirmation, the device shows which ones. Select **Retry registration**, or ask a supervisor to receive them with a standard receiving menu item.

After confirming, select **New order** to start the next order. On a pallet menu item you can keep building the same pallet with another order.

## 5. Pallets (mixed license plate menu items)

On a pallet menu item, lines are put on the license plate you scanned. Select **LP Complete** to register everything on the pallet and create its put-away work. One pallet can hold lines of several orders.

After **LP Complete**, if the pallet held lines of only one order you created on the device and that order isn't confirmed yet, the device stays on that order: it shows *The license plate is complete. Continuing purchase order ...* and asks for the next license plate. Scan a new plate to add more lines to the order, or select **Purchase order complete** to review and confirm it.

If the pallet held lines of several orders, or the order is already confirmed, the device returns to the vendor screen; use **Resume order** there to continue an earlier order. When the lead created the order, the device asks for the next order number.

## 6. Put-away and labels

Put-away work appears in the standard work list. Complete it with your usual put-away menu item; the location comes from the location directives as always. License plate labels print as your administrator has set up the standard printing, at receipt or at put-away.

## 7. Corrections

| Situation | What to do |
|---|---|
| Wrong quantity or item, order not confirmed yet | Use **Show list** and change the quantity, or set it to 0. |
| Wrong pallet line, pallet not complete yet | Use **Show list** on the pallet and **Modify**. |
| Registered, product receipt not posted yet | Ask a supervisor to cancel the put-away work. If **Unregister receipt when canceling work** is on, this unregisters the line and deletes it. |
| Product receipt already posted | Cancel or correct the product receipt first, as standard. |

**Audit.** Each line the device added records the mobile worker who added it, in **Blind receipt worker**, and when, in **Blind receipt added**, under **Line details > General > Blind receipt** on the purchase order line. The bill-to customer is on the order header as **Bill-to customer (mobile receipt)**.

## 8. Messages

| Message | Cause | What to do |
|---|---|---|
| *Mobile device menu item ... has no blind receipt profile.* | The menu item isn't set up. | Ask a supervisor to set the profile on the menu item. |
| *Blind PO receiving isn't enabled for warehouse ...* | Your warehouse doesn't use blind PO receiving. | Ask your administrator. |
| *Vendor ... has no items it's approved to supply.* | No item the vendor delivers is set up for receiving. | Contact a supervisor. |
| *No bill-to customer is set up for vendor ...* | The vendor has no customer mapped. | Contact a supervisor. |
| *Blind receipt profile ... uses the approved vendor list item rule, but the approved vendor list is turned off.* | The menu item's setup doesn't match the system configuration. | Contact a supervisor. |
| *Item ... isn't on the approved vendor list for vendor ...* | The item isn't approved for this vendor. | Set it aside and ask a supervisor. |
| *Item ... doesn't belong to vendor ...* | The item's primary vendor is another vendor. | Set it aside and ask a supervisor. |
| *Item ... is stopped for purchasing.* / *doesn't use warehouse management processes.* | The item can't be received this way. | Set it aside and ask a supervisor. |
| *Item ... is a catch weight item.* | This menu item can't receive catch weight items. | Ask a supervisor. |
| *Purchase order ... must be approved through change management before it can be confirmed.* | The order is waiting for approval. | Contact a supervisor. The order stays open. |
| *Purchase order ... wasn't confirmed. The order stays open.* | Confirmation failed; the reason is shown with it. | Contact a supervisor. |
| *Item ... on line ... needs a batch number.* / *serial number* | A tracked item is missing its number. | Enter it, or ask a supervisor. |
| *Serial number ... of item ... is already in inventory or entered on another line.* | The serial number was scanned twice, is on an open license plate, or is already received. | Check the label and scan the right serial number. |
| *Purchase order ... is under change management, so it can't be received blind.* | The lead's order is for a vendor with change management. | The lead creates the order for a vendor without change management, or it's received with a standard receiving menu item. |
| *Purchase order ... isn't a blind receipt order.* / *is for warehouse ...* | The lead's order is in the wrong pool or warehouse. | The lead corrects the order. |
