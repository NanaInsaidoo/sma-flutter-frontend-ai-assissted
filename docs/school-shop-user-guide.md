# School Shop User Guide

**Updated 22 December 2026**

## Purpose

The School Shop records physical stock, who is responsible for it, sales, customer collections, returns, physical counts, cash remittances, and the information needed for accounting. It is designed for schools that sell books, uniforms, stationery, food portions, learning materials, toiletries, sports items, and similar goods.

The system does not replace the school’s bank account or general ledger. It creates controlled, auditable shop records that can be exported and given to the accountant.

## The four records that must not be confused

| Record | What it means | What changes it |
|---|---|---|
| Item type | A reusable definition such as “Exercise Book, 80 pages” | Create, edit, archive, or restore an item type |
| Inventory | The quantity physically owned by the shop | Add stock, confirmed handovers, completed sales, accepted returns, and approved adjustments |
| Sale | Money received for named items from a buyer | Sell and give now, or sell for store collection |
| Custody | Where the stock or cash is currently held | Confirmed stock handovers, releases, staff hand-backs, reconciliations, and cash remittances |

Always convert bulk goods into the unit that will be sold before recording them. For example, divide a 50 kg bag of rice into the portions the school will sell, then record the number of portions. Do not record one bag and later sell it as unrelated portions.

## Who can do what

| Shop permission | Workspace | Main access |
|---|---|---|
| Office management | Shop Office | Inventory, handovers, staff permissions, returns, reconciliations, cash remittances and school-wide reports |
| Cashier | Shop Office | Receives payments for stock held by any active seller and issues collection tokens |
| Seller (sell and release) | Seller | Receives assigned stock, collects payment for their own stock, releases goods and accounts for personal stock and money |
| Seller (release only) | Seller | Receives assigned stock and releases paid collections, returns stock and requests reconciliation |
| Independent approver/resolver | Requests & Approvals / Shop Office | Reviews financial and stock corrections using the school's existing approval permissions |

School administrators, head teachers, owners and bursars retain office management access. They may delegate office management to another active staff member, and managers may assign cashier and Seller permissions. Each staff member can combine office and Seller permissions. Disabling a permission stops new work requiring that permission while preserving previous custody, payments and outstanding settlement records.

## Shop navigation

Open **School Shop** from the main dashboard. Staff with only one permitted workspace enter it directly. Staff with both permissions can choose **Shop Office** or **Seller** and use **Switch workspace** to move between them.

In **Shop Office**:

- Managers use **Overview**, **Item types**, **Inventory**, **Stock handovers**, **Shop staff**, **Reconciliation**, **Cash remittances**, **Returns**, **Reports** and **Audit trail**.
- **Shop staff** lists each person once with all assigned shop permissions. School administrators and bursars can delegate office management. Managers can grant cashier and seller access.
- **Reconciliation** opens **Staff accounts** for other staff and **My account** for personal accountability when that staff member has the relevant permissions. Each tab shows its own pending count.
- Cashiers open **Sales** and select **Receive payment**. They choose an active stock holder, record payment and issue a collection token. They can review receipts, remit their own collected cash and request reconciliation.
- A manager who is also a cashier can perform both sets of activities in Shop Office.

In **Seller**:

- **Items for sale** lists the school shop catalogue and selling prices.
- **My stock** shows personal stock and allows confirmation of handovers and stock returns.
- **Sales & receipts** includes immediate handover and later collection actions, together with personal sales history and receipt access. Sellers with payment access can sell their own confirmed stock.
- **Release goods** enables each stock holder to fulfill a paid order addressed to them.
- **My cash remittances**, **My returns** and **My reconciliation** cover personal accountability.

Managers can select **All shop staff** or search for one staff member on management pages. Pending requests are counted on the relevant menus and account tabs.

### Common school setups

| Setup | Permissions and flow |
|---|---|
| One person operates the shop | Give the administrator Seller payment access as well as office management. They prepare and receive their own stock, then sell and release in Seller. |
| Office collects, another person releases | Give the office staff Cashier access. Assign the stock recipient as a release-only seller. The cashier selects the stock holder and issues a token for that seller to fulfill. |
| Multiple independent sellers | Assign Seller payment access and stock to each seller. Each handles payment and release for their own stock. |
| Mixed operations | Combine Cashier access in Shop Office and the two Seller access levels. Each payment is attributed to the person who collected it, and each stock release is attributed to the responsible holder. |

Staff normally choose another active shop manager to conduct their personal reconciliation. A manager may complete a self-reconciliation only when they are the sole active shop manager. A self-reconciliation and any recorded differences are identified in the audit trail.

## Recommended setup order

1. Create the reusable item types.
2. Add the quantities physically entering the shop.
3. Grant the required permissions in Shop staff.
4. Hand stock to each seller and obtain confirmation.
5. Start selling.
6. Reconcile each seller at the school’s chosen frequency.
7. Record cash remittances when cash changes custody.
8. Export the shop report for management and accounting.

## 1. Item types

An item type defines what the item is. It does not add any quantity.

### Add an item type

1. Open **Item types**.
2. Select **Add item type**.
3. Enter the item name.
4. Choose a category. If the correct category is missing, choose **Other** and type the new category.
5. Choose the selling unit, such as piece, book, bottle, set, or pack.
6. Choose whether the item code will be generated or entered manually.
7. If entering a code, use a unique value. The form visibly warns when the code is already used.
8. Enter a low-stock alert level.
9. Save.

The item code is optional when automatic generation is selected. A school should use short, understandable codes where practical, such as `EXB-80` for an 80-page exercise book.

### Edit, archive, and restore

Use the item’s Actions menu to edit its definition. An item with stock or history is archived rather than deleted. Archived items remain available through the archived filter and can be restored. Historical receipts never lose their item description.

## 2. Inventory

Inventory is the current physical stock position. The main table emphasizes the item, available quantity, stock with staff, reserved quantity, selling price, and status. Select an item or open its Actions menu for more information.

New item types stay in the Item types catalogue until their first stock receipt. Add stock can select any active item type. Once an item has been stocked, it remains in inventory even if its balance falls to zero.

### Add stock

1. Open **Inventory**.
2. Select **Add stock**.
3. Search for and select an existing item type. If it does not exist, open the item-type form, save the definition, and return to Add stock.
4. Enter the quantity received.
5. Enter the **unit cost price** for this receipt. Enter the **unit selling price** for an item receiving its first stock. An existing item’s selling price is shown and locked. Both prices are per selling unit.
6. Add another line when several items entered the shop together.
7. Optionally enter a reference and note.
8. Save the stock entry.

The line total is quantity multiplied by unit cost. Stock history records each receipt separately. Accounting records the actual supplier payment independently.

### Change a selling price

1. Open **Inventory → Current stock** and find the existing item.
2. Open the Actions menu or item details and select **Change selling price**.
3. Enter the new price and save before receiving additional stock at that price.

The new selling price applies to future sales from central stock and stock held by sellers. Previous sales and paid collection orders retain their recorded prices.

### Stock cost batches and profit

Each stock receipt retains its individual unit cost. For example, receive 10 books at GHS 1.00 and later 5 books at GHS 1.50 while the selling price stays GHS 2.00. When 12 books are sold from those available batches, the recorded cost is GHS 13.00 (10 × GHS 1.00 plus 2 × GHS 1.50) and gross profit is GHS 11.00. The oldest available costed units are allocated first. The allocated costs follow the items through handovers, reservations, sales, customer and staff returns, quarantine and reconciliation. Open the inventory item details to see **Stock cost batches**.

### Understanding quantities

| Quantity | Meaning |
|---|---|
| Central available | In the central shop and free to hand over or sell |
| With staff | Confirmed as physically held by sellers or store staff |
| Reserved | Committed to a pending handover, customer collection, or return process |
| Quarantined | Returned or disputed stock that must not be sold until inspected and corrected |
| Total on hand | Central stock plus confirmed staff-held stock and quarantined stock, as displayed by the system |

Reserved goods cannot be sold again. The system blocks any quantity greater than the available balance and shows a prominent explanation.

### Inventory adjustments

Use an adjustment only when the recorded balance must be corrected—for example, damage, loss, data-entry error, or a physical-count difference that is not being resolved through reconciliation.

1. Open the inventory item’s Actions menu.
2. Select the adjustment action.
3. Enter the proposed correct quantity and a specific reason.
4. Choose a different eligible approver.
5. Submit.

The balance does not change while the request is pending. Approval applies the change once and writes an audit record. Rejection keeps the original balance.

The **Current inventory** table shows central stock, stock with sellers, available to sell, total stock and quantities held for inspection. The **Quarantine** view supports moving unreserved central stock into quarantine and returning inspected stock to central inventory. Enter the physical quantity and reason for each movement. When restoring stock, confirm that it is fit for resale and confirm the selling price. If the price differs from the original item, restored units enter a separate resale item type at that price. Stock movements are recorded in Stock history. Open **Inventory → Quarantine** to see the items held for inspection and their quarantined quantities. Central stock and stock with sellers reflect physical custody, while available stock excludes customer reservations, pending handovers and returns, and quarantined stock. Total stock includes goods held for inspection. Open the item details to see each holder and reservation.

## 3. Shop staff and stock handovers

### Assign shop permissions

1. Open **Shop Office → Shop staff** and select **Add shop staff**.
2. Type at least two characters of the staff member's name or sign-in name and select the active staff member.
3. Set **Seller access** to None, Release only, or Sell and release. Select **Cashier** and **Office manager** as applicable.
4. Select **Save permissions**. Each person appears once with all active permissions.

Use **Edit permissions** to change or remove individual grants and **View activity** to review custody and payment history. Office management granted by the school role is shown as such and cannot be removed through the shop permissions form. When someone leaves, arrange outstanding collections, stock hand-backs, cash remittance and final reconciliation. Remove the relevant permissions when new selling or office activity should stop. Previous records remain available for settlement.

### Prepare a stock handover

1. Open **Stock handovers**, or use **Prepare handover** from an in-stock inventory item.
2. Select an active seller.
3. Select a valid item with central stock available.
4. Enter the quantity and optional location or note.
5. Review the confirmation showing the item, recipient, quantity, and central balance after reservation.
6. Confirm the preparation.

At this point the goods have not changed custody. The quantity is reserved in the issuer’s custody and cannot be sold or handed to someone else.

### Recipient confirms receipt

The recipient physically counts the goods, opens **Seller → My stock** or the pending stock handover in **Requests & Approvals**, and selects **Confirm receipt**. The quantity entered must match the handover exactly, and the recipient must confirm that the items are physically in their possession. Confirmation moves custody to the recipient in one transaction. If there is a problem, the recipient selects **Report problem**.

### Cancel before confirmation

The issuer may cancel only while confirmation is pending. The confirmation asks the issuer to affirm that the goods are still in the issuer’s custody and were not handed to the recipient. Cancellation then removes the reservation. Never cancel after physically giving the goods to the recipient.

## 4. Selling

An active Seller can sell only stock assigned to them, either immediately or for later collection. A Cashier can receive payment for stock held by any seller and issue a collection receipt. A manager must hold the relevant shop responsibility to make personal sales.

The buyer may be a student, staff member, guardian/other known person, or walk-in customer. For students and staff, type the name and choose a suggestion. If no appropriate match appears, the typed name can be retained for an external or temporary buyer where the form permits it.

### Sell and give now

Use this when the same person receives payment and physically hands over the item.

1. Open **Seller → Sales & receipts**.
2. Select **Sell and give now**.
3. Find or enter the buyer.
4. Type the item name and select a suggestion showing item, availability, and unit selling price.
5. Enter the quantity.
6. Choose Cash or Mobile Money (MoMo). MoMo goes directly to the school’s designated account. Record the payment reference.
7. Confirm payment and handover.
8. Print, download, or share the receipt if needed.

The sale, payment, and stock reduction are completed together. Physical cash becomes the seller’s recorded cash responsibility until remitted or reconciled. MoMo receipts are verified separately against the school account records.

### Sell for store collection

Use this when one person receives payment and another person or store releases the goods.

1. Open **Shop Office → Sales** and select **Receive payment**. A seller who takes payment for their own stock opens **Seller → Sales & receipts** and selects **Sell for later collection**.
2. Choose the stock holder who will release the goods. A Seller can select their own stock; a Cashier can choose another stock holder.
3. Find the buyer and select items available with that stock holder.
4. Record payment and give the buyer the receipt and collection token.
5. The selected stock holder's quantity becomes reserved immediately and cannot be sold again.

The receipt can be reopened from Sales history. Outstanding collections outside the selected date range also remain accessible in Sales. Receipts support print, download, and share.

## 5. Release goods

1. Open **Seller → Release goods**. The history table lists goods already released by you.
2. Select **Release goods** to open the collection dialog.
3. Enter the buyer’s collection token or search using the buyer’s name/reference where available, then select **Find order**.
4. Select the matching order and check its buyer, receipt, item lines, quantities and collection status.
5. Physically count the goods and confirm release. The completed collection appears in the paginated history table.

The store person cannot browse collection tokens. Repeated invalid token attempts are logged and the interface warns the user. A valid token reveals the matching paid order so it can be checked. A collected or cancelled order cannot be released again.

## 6. Sales and receipts

Sales contains separate History and Performance views. Use the date presets and sortable columns in History to review date, receipt, buyer, collection method, seller, payment method, status, and total. Managers see school-wide activity and can focus on one seller. Regular sellers receive only their own records from the server.

Select a receipt reference or Details to open the sale. The stored receipt remains the official historical version even if an item name or selling price changes later.

## 7. Customer returns, cancellations, and refunds

Returns preserve the original sale. They never delete or rewrite it.

### Customer returns collected goods

1. The seller who released the goods opens **Seller → Release goods**, selects the original released order’s **Details**, then selects **Start return**.
2. Choose the returned item, quantity, condition and reason. Confirm physical receipt of the returned goods.
3. Choose **Refund**, **Replacement**, or **Return only**.
4. For a refund, review the amount calculated from the original sale. For a replacement, select a stock holder with enough confirmed stock of the same item. If stock is unavailable, request a refund instead.
5. Submit the request to a different authorized approver. Approval records the returned stock and authorizes the selected outcome.

Approval updates stock immediately. Good items return to saleable central stock. Damaged or uncertain items go to stock held for inspection and cannot be sold.

| Outcome | After approval |
|---|---|
| Refund | The approved amount appears in **Expenses & Petty Cash → Shop refunds** for payment by Accounting. |
| Replacement | Available stock is reserved for the named holder, and a replacement collection token is generated. |
| Return only | The return completes without payment or replacement. |

For replacement, read the token from the approved return and give it to the customer. The assigned stock holder opens **Seller → Release goods**, enters the token and confirms physical handover. The replacement is then completed. Stock availability is rechecked at approval; unavailable stock requires a new refund request.

### Accountant records a refund payment

Open **Expenses & Petty Cash → Shop refunds**. Pay the approved amount through the appropriate accounting book or payment account, then record the actual payment method, payment date, account/book and payment reference or voucher. Confirm that the customer has been paid. The approved return remains **Refund pending** until Accounting records payment. The original sale and receipt then show **Partially refunded** or **Fully refunded** according to the cumulative amount actually repaid. If another approved refund still awaits payment, the sale remains **Refund pending**. Accounting-funded refunds do not reduce a seller's shop cash custody.

### Cancel a paid order awaiting collection

Approval releases the reserved stock and sends the approved refund to the same Accounting register. The payment and approval remain linked to the original receipt.

### Staff hands stock back to the store

Open **Returns → Stock hand-backs** to review staff returns. Customer returns and refunds have their own **Customer returns** view. Each view displays its pending transaction count.

The current holder opens **Seller → My stock**, then uses the item’s Actions menu and selects **Return items**. Another authorized store person physically counts and enters the quantity received. The count must match the requested quantity exactly, and the receiver must confirm that the items are physically in their possession. If the count differs, the receiver can report a hand-back problem. Accepted good stock returns to central inventory, and damaged stock is quarantined. The record identifies who returned it, who received it, the quantity, condition, date, and any reported problem.

## 8. Reconciliation

Reconciliation checks the stock and money of one responsible seller or cashier. The count covers that person's physical custody and payment records for a defined period.

### Request a reconciliation

1. A seller opens **Seller → My reconciliation**. A cashier or manager with personal shop responsibility may open **Shop Office → Reconciliation → My account**.
2. Select **Request reconciliation**, choose the active manager who will conduct it, enter the reason and submit.
3. The request appears in the chosen manager’s **Staff accounts** pending count, and the requester's **My account** (or **My reconciliation**) shows who is expected to conduct it.
4. The staff member can continue selling until the count starts. They can withdraw an unstarted request if they need to choose a different manager.

### Start and conduct a reconciliation

1. Open **Shop Office → Reconciliation → Staff accounts**.
2. Review a pending request assigned to you and select **Start count**, or select **Start reconciliation** and choose the seller or cashier to be counted.
3. The count temporarily pauses selling, stock movements and cash remittances for that person. Other staff can continue operating.
4. Enter one physical quantity per item. The expected figure combines accepted handovers of the same item and includes physically held reserved collections. Central inventory is outside the person's count.
5. Count the physical cash attributed to the person. Verify MoMo receipts separately using school account transaction evidence.
6. Enter an explanation for every shortage or surplus. Select **Compare** and review the differences.

Drafts save automatically and can be reopened. Use **Refresh expected balances** if the underlying stock or money records change. Check the updated physical quantities before submitting.

### Review and close an independent count

1. The manager sends the count to the staff member for acknowledgement.
2. The staff member opens **My reconciliation** or **Reconciliation → My account** and acknowledges or disputes the figures.
3. A matching count closes as **Closed balanced**. Differences or disputes go to the selected independent resolver, who reviews the evidence and confirms the final correction or requests a recount.
4. On resolution, the system posts each confirmed difference once and records the decision in the audit trail.

Stock shortages are deducted from the oldest unreserved handovers first, and surpluses are added to the most recent confirmed handover. Their specific batch costs are preserved.

### Self-reconciliation for the only active manager

If the requester is the sole active shop manager, they may select themselves in **My account** or **Seller → My reconciliation**. Open the request and select **Start self-reconciliation**. Enter the stock and money counts, compare the results and select **Confirm self-reconciliation**. Explain any differences and confirm the final result before the changes are recorded. The audit trail identifies the count as self-reconciliation. If another active manager is available, select that person to conduct the count instead.

## 9. Cash remittances

A cash remittance transfers physical shop cash from one responsible staff member to another. MoMo is paid directly into the school’s designated account and is checked separately during reconciliation.

1. Open **Seller → My cash remittances** or **Shop Office → My cash remittances** when receiving payments in the office.
2. Select **Remit collected cash**. The form displays **Available to remit** and any amount already awaiting receipt.
3. Choose the receiving shop manager and enter the actual cash amount and optional note.
4. Enter an amount greater than zero and no greater than the available recorded shop cash. The form checks the amount immediately, marks an excessive or invalid amount and disables submission until corrected. The server rechecks the available balance when saving.
5. Submit the remittance. The recipient counts the cash and confirms or reports a problem in **Shop Office → Cash remittances**.

For example, if GHS 200.00 is recorded in your custody and GHS 50.00 is awaiting receipt, you can submit another remittance of up to GHS 150.00. The GHS 50.00 stays in your recorded custody until confirmed, but is unavailable for another remittance. After confirmation, the recipient becomes responsible for the transferred cash. Cancellation or rejection releases the pending amount. These rules account for earlier confirmed payments and remittances, as well as confirmed reconciliation differences.

Record only shop-sale cash. Keep tips separate and investigate unexplained cash differences through reconciliation. Review and export pending and confirmed remittances from the sortable cash remittance table.

## 10. Reports and accounting handoff

1. Open **Shop Office → Reports**. Choose Today, Last 7 days, Last 30 days, This term, This year or **Custom dates**.
2. Use **Report type** to display one report at a time. Change the selection to see another report for the same period.
3. Select **Generate PDF report**. The visible report is selected initially. Tick any additional sections you want, or use Select all or Clear all. At least one section must be selected.
4. Select **Generate PDF** to produce a dated report containing the chosen sections. Use **Export accounting CSV** for the complete dated accounting entries.

The available report types include:

- summary;
- sales and payment entries;
- daily sales summaries;
- item performance;
- inventory position and cost value;
- inventory adjustments, quantity changes, approval status, and value changes at unit cost;
- stock held by staff;
- customer returns and refunds;
- reconciliation decisions and posted differences;
- cash remittances;
- current cash responsibility.

The **Accounting CSV** gives the accountant one dated, reference-based file containing sales, refunds, cost of sales, gross profit, reconciliation differences, approved inventory adjustments, cash remittances, and the closing cash-responsibility snapshot. A remittance is identified as an internal transfer so it is not counted again as income.

For accounting, export a closed period and provide the CSV and PDF with source documents such as supplier invoices, Mobile Money statements, deposit slips, and refund evidence. The accountant can use the records to prepare journals, cost of sales, inventory values, cash controls, management accounts, and final accounts. The report is source information; formal ledger posting remains an accounting responsibility.

## 11. Audit and control rules

- Independent approval is required for inventory adjustments, return requests and disputed reconciliation differences.
- A sole active shop manager may complete a self-reconciliation with the required explanations and audit record. Otherwise another active manager conducts the personal count.
- A seller sees their personal operational records. Managers may review all shop staff or select one person. Staff accounts and My account show separate reconciliation records and counts.
- A stock handover changes custody only after the recipient confirms.
- Paid but uncollected stock is reserved and unavailable for another sale.
- Collection tokens are not browseable by release staff.
- Original sales and payments are retained when a return, refund, cancellation, or correction occurs.
- Inventory changes, approvals, releases, remittances, and reconciliation decisions are timestamped and auditable.
- Cost prices are management information and should not be shown to ordinary sellers or customers.

## Daily checklist

### Seller

- Confirm any stock received before selling it.
- Record every buyer, item, quantity, payment method, and Mobile Money reference.
- Give or send the official receipt.
- Keep pending collection goods separate from available goods.
- Remit cash when required and obtain confirmation.
- Respond promptly to reconciliation acknowledgment requests.

### Manager or store staff

- Review low-stock and pending-action alerts.
- Complete or investigate pending stock handovers and collections.
- Confirm physical cash remittances after counting. Verify that MoMo receipt references match the school’s account records.
- Review returns, refunds, quarantined items, and exceptions.
- Reconcile the selected seller before ending the control period when required.

## Weekly or periodic checklist

- Reconcile each active seller separately.
- Review disabled sellers who still hold stock or cash.
- Check quarantined stock and decide the approved next action.
- Compare cash remittances with deposits or the finance-office record.
- Export the period report and retain supporting documents.
- Review the audit trail for unusual reversals, failed token searches, shortages, or repeated adjustments.

## Getting help

When reporting a problem, provide the school, page, user role, item or receipt reference, date and time, action attempted, and the exact on-screen message. Do not send passwords or collection tokens in ordinary support messages.

## Common messages and what to do

| Message | Meaning | Action |
|---|---|---|
| No active sellers available | No eligible staff member can receive a new handover | Add or restore a seller first |
| Only X units are available | The requested quantity exceeds free stock | Reduce the quantity or add/return stock |
| Item code already used | Another item type has the same code | Enter another code or select Auto-generate |
| Pending collection | Payment is complete but goods have not been released | Use Release goods or request an approved cancellation |
| Pending receipt | A stock or cash handover awaits the recipient’s physical confirmation | Recipient must count and confirm or reject |
| Reconciliation in progress | Operations for that seller are temporarily locked | Finish or cancel the reconciliation |
| Amount cannot exceed GHS X | The remittance exceeds available recorded cash | Correct the amount or reconcile the discrepancy |
| Awaiting [manager’s name] | A personal count request has a designated manager | The selected manager reviews and starts the count |
| Quarantined | The item is not approved for sale | Inspect it and use the authorized correction process |
| Refresh and recount | Stock or money changed after the count began | Refresh the snapshot and repeat affected counts |

## Status quick reference

| Status | Plain meaning |
|---|---|
| Pending acceptance / receipt | Waiting for the recipient to count and confirm |
| Active | Available for the permitted next action |
| Reserved | Committed and unavailable for another transaction |
| Pending collection | Paid; waiting for goods to be released |
| Collected | Goods were handed to the buyer |
| Pending approval | Waiting for a different authorized person |
| Refund pending | Return/cancellation approved; awaiting Accounting payment |
| Replacement pending | Replacement stock reserved; awaiting physical collection |
| Completed | All required steps finished |
| Rejected | Reviewer did not approve the request |
| Cancelled | The process ended without completing its intended movement |
| Awaiting manager | Reconciliation requested and waiting for the manager to conduct it |
| Disputed | The counted seller disagreed with the reconciliation |
| Closed balanced | Reconciliation completed with no difference |
| Closed with differences | Reconciliation completed and confirmed differences were posted |
