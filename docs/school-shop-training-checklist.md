# School shop training and scenario checklist

Use training records and staff accounts for this walkthrough. Tick each scenario after completing the action and checking the expected result. Record the receipt, item, handover or request reference for any issue found.

## 1. Set up the shop and staff permissions

Use **Shop Office → Shop staff** to add or edit permissions. Each person should appear once.

- [ ] Add an active staff member as a seller who can sell and release their own stock.
- [ ] Add a release-only seller who can receive stock and release paid orders.
- [ ] Add a cashier who can receive payments against stock held by any active seller.
- [ ] Add an office manager and confirm that inventory and staff administration are available.
- [ ] Give an administrator both office-management and seller access and switch between the two workspaces.
- [ ] Test a cashier who is also an office manager.
- [ ] Test a staff member with Seller and Cashier permissions and verify that each workspace offers the appropriate actions.
- [ ] Verify that an office manager without cashier access cannot receive payments.
- [ ] Verify that a release-only seller cannot receive payment or make a new sale.
- [ ] Change a seller to release-only access and restore their selling permission.
- [ ] Assign cashier and seller access to one person, remove just cashier access, and verify seller access remains.
- [ ] Check inherited office management access and verify that a seller-only account enters Seller directly.

## 2. Item types and opening inventory

- [ ] Create an item type using an automatically generated item code.
- [ ] Create an item type with a manually entered unique code and test a duplicate code.
- [ ] Create a new category and item type, and create a variant for an item with a different colour, size or description.
- [ ] Verify that a newly created item type remains in Item types until stock is received.
- [ ] Edit an item description and its low-stock threshold.
- [ ] Add initial physical stock with quantity, unit cost, and unit selling price.
- [ ] Add several stock lines in a single entry and receive another quantity of an existing item at the current selling price.
- [ ] Receive a second batch at a different unit cost. Verify the individual batches and their costs in the inventory item details.
- [ ] Verify that the existing selling price is locked when adding stock. Change the price through the separate Inventory action first and confirm the new price applies to unsold central and seller-held stock.
- [ ] Confirm that previous sales and paid orders retain their original selling prices.
- [ ] Sell across two available cost batches and verify the oldest available units and specific cost of sales. Check that costs remain linked through handovers, returns, quarantine and reconciliation.
- [ ] Check Current stock, the item details and Stock history after receiving stock.
- [ ] Check central stock, stock with sellers, available to sell, total stock and quantities held for inspection.
- [ ] Sell or transfer stock until an item reaches its low-stock threshold and then zero availability.
- [ ] Confirm that a previously stocked item remains visible when sold out.
- [ ] Archive an empty item type, restore it and verify that historical records remain available.
- [ ] Attempt to archive an item that still has physical or quarantined stock and verify that the system prevents it.

## 3. Stock handovers to sellers

- [ ] Prepare a handover from central stock to Seller A, enter the collection point and verify that the quantity becomes reserved.
- [ ] Confirm the prepared handover as Seller A from My stock or Requests & Approvals.
- [ ] Enter an incorrect received quantity and verify that confirmation is blocked until the physical count matches exactly.
- [ ] Attempt to confirm without confirming physical possession of the goods.
- [ ] Report a problem with a pending handover and review the reported issue from the office.
- [ ] Cancel an unaccepted handover while the goods remain in the issuer's custody and verify that reserved stock is released.
- [ ] Prepare and confirm handovers of the same item to two different sellers.
- [ ] Prepare another handover of the same item to the same seller and check the resulting custody totals.
- [ ] Attempt to issue more than the available central stock or issue already-reserved stock.
- [ ] Check that the pending stock-handover menu count decreases after the recipient confirms or resolves the request.

## 4. Sales and immediate handover

- [ ] Sell and release an item immediately from Seller A's confirmed stock using Cash.
- [ ] Sell using Mobile Money paid directly into the school account and record its transaction reference.
- [ ] Select a student buyer and make a sale.
- [ ] Record a sale to a staff member, guardian or walk-in customer.
- [ ] Sell several item lines in one transaction.
- [ ] Attempt to sell more units than the seller has available and confirm the quantity warning.
- [ ] Verify that Seller A can sell only stock in their own custody, even if they also have administrator access.
- [ ] Verify that an immediate sale reduces the seller's physical stock and records the payment against the correct person.
- [ ] Reopen, print, download or share the receipt from Sales history.
- [ ] Review the original sale, payment method, processed-by person, and item quantities.
- [ ] Open Item performance and change the date range independently of the sales-history view.

## 5. Cashier payments and later collections

- [ ] In Shop Office → Sales → Receive payment, search by item name or code. Check that only sellers with confirmed, available stock appear.
- [ ] Search for an item held only in central stock. Prepare a handover, check again while pending, then confirm it and reopen checkout to find the item.
- [ ] Select two items from Seller A and one from Seller B using Add another item. Remove one line, add it back and check the updated total.
- [ ] Select the same product from both sellers. Check that the basket keeps the quantities and seller names separate.
- [ ] Take one payment. Verify that the screen and PDF group items by seller and collection point. Check the directions for a missing collection point.
- [ ] Check that paid-but-uncollected stock is reserved while its physical custody remains with the seller.
- [ ] Give the customer the receipt and collection token.
- [ ] As the first seller, find the order in Release goods using the token. Confirm only that seller’s items and check Partially collected on the cashier’s receipt.
- [ ] Reuse the same token as the second seller. Complete the remaining handover and check Collected. Repeat the lookup by receipt number and buyer name.
- [ ] Check that the first seller cannot release their items twice and that an unrelated seller sees no matching order.
- [ ] Check that Start return is unavailable until all items are collected and that whole-order cancellation is unavailable after the first handover.
- [ ] Compare each seller’s released goods history and verify that both sellers’ reservations are cleared.
- [ ] Reopen an outstanding receipt outside the selected Sales date range and locate its token.
- [ ] Request cancellation of a paid order that the buyer has not yet collected, approve the request and check that the reservation is released and Accounting receives the refund.
- [ ] Reject a cancellation request and verify that the original collection can proceed.

## 6. Customer returns and refunds

Start from the seller who released the goods using **Seller → Release goods → Details → Start return**. Use the original receipt.

- [ ] Return an undamaged item and request Return only.
- [ ] Return a damaged item and request Return only. After approval, it should appear in Quarantine.
- [ ] Return only part of a customer's purchased quantity and request a refund.
- [ ] Return the remainder in a later request and confirm the cumulative refund cannot exceed the original payment.
- [ ] Try to submit more units than the original receipt has remaining to return.
- [ ] Attempt a return without confirming physical receipt of the goods.
- [ ] Attempt to request a customer return as the cashier who did not release the goods.
- [ ] Approve an undamaged-item return and verify that saleable central stock increases at approval.
- [ ] Approve a damaged or unsellable-item return and verify that quarantined stock increases at approval.
- [ ] Reject a customer return and verify that recorded stock and payments are preserved.
- [ ] Check the number of pending customer returns and the request details in the Customer returns view.
- [ ] On a shared receipt, return one item through the seller who released it. Verify that only that seller’s eligible items appear.
- [ ] Record a partial refund in **Expenses & Petty Cash → Shop refunds**. Verify the main school account, select the method and date, enter the reference and confirm payment.
- [ ] Compare the receipt and PDF before and after payment. Check the refunded item, the original payment, the amount refunded and the net payment.
- [ ] Verify that the sale and receipt show Partially refunded after actual payment.
- [ ] Record the remaining approved refund and verify that both show Fully refunded.
- [ ] Test two approved refunds for one sale. Pay one and confirm the sale remains Refund pending while another approved payment is outstanding.
- [ ] Attempt to record the same approved refund twice or enter a payment amount that differs from the approved amount.
- [ ] Verify that recording a refund payment does not repeat the stock movement or reduce the seller's physical cash custody.
- [ ] Request a replacement of the same item when sufficient confirmed stock is available. Select the replacement holder and approve the request.
- [ ] Release the approved replacement using its replacement token and confirm physical handover.
- [ ] Try to request a replacement when insufficient stock is available and verify that the replacement option is unavailable.
- [ ] Test a customer return with no refund or replacement and verify that the return completes after approval.

## 7. Staff stock hand-backs

Use **Seller → My stock** to initiate a hand-back and **Returns → Stock hand-backs** to review its receipt.

- [ ] Return part of a seller's unsold stock to the shop office.
- [ ] Return the remainder of a stock assignment and verify the resulting central and seller quantities.
- [ ] Attempt to hand back items already reserved for a paid customer collection.
- [ ] As the receiving manager, enter the exact physically received quantity and confirm possession.
- [ ] Enter a lower or higher received quantity and verify that receipt cannot be confirmed.
- [ ] Report a hand-back problem when the items or quantities do not match.
- [ ] Attempt to receive your own hand-back and verify that another authorized receiver is required.
- [ ] Receive damaged stock into quarantine and good stock into saleable central inventory.
- [ ] Verify that the Stock hand-backs view and Customer returns view have separate records and pending counts.

## 8. Quarantine and resale

Open **Shop Office → Inventory → Quarantine**.

- [ ] Move part of an item's unreserved central stock into quarantine and record the reason and physical confirmation.
- [ ] Attempt to transfer more than the free central stock or transfer an unverified quantity.
- [ ] Verify that the quantity becomes unavailable for sale while total school-owned stock stays constant.
- [ ] Check that Quarantine lists only items with quantities held for inspection.
- [ ] Return some inspected goods to inventory at the original confirmed selling price.
- [ ] Return inspected goods at a reduced price and verify that the restored units enter a separate resale item type. Check that ordinary stock retains its original price.
- [ ] Restore another quantity at the same reduced price and check reuse of the corresponding resale item type.
- [ ] Attempt to return more than the quarantined quantity or restore goods without confirming fitness for resale and the selling price.
- [ ] Hand over discounted resale stock to a seller and sell an inspected item at its confirmed resale price.
- [ ] Verify that Stock history and the audit trail identify who moved stock, the quantity, reason and any new resale item type.

## 9. Missing stock and inventory adjustments

- [ ] Record a missing-item discrepancy from central inventory by requesting a lower corrected quantity with a reason.
- [ ] Request an upward count correction when physical goods exceed the recorded stock.
- [ ] Confirm that the recorded stock does not change while an adjustment awaits independent approval.
- [ ] Approve a count correction and verify that the quantity changes once. Check the audit trail.
- [ ] Reject an adjustment and verify that the original stock balance is retained.
- [ ] Attempt to approve your own adjustment, or reduce the total below stock already reserved.
- [ ] Change stock after submitting an adjustment and verify that the system requires a fresh request for the updated balance.
- [ ] Verify the difference between moving stock to quarantine and an actual inventory shortage. A quarantine move preserves total physical stock while a confirmed shortage reduces the recorded balance.

## 10. Seller and cashier reconciliation

- [ ] Request a personal reconciliation in Seller → My reconciliation or Shop Office → Reconciliation → My account. Select a named manager and enter a reason.
- [ ] Verify that only the assigned manager can start the pending request and that the requester sees who is responsible.
- [ ] Verify that Staff accounts and My account show separate records and pending counts, and that the main Reconciliation count updates without double-counting.
- [ ] Withdraw an unstarted request and confirm that the pending count decreases.
- [ ] Start reconciliation as an independent manager for one particular seller.
- [ ] Verify that the seller's multiple accepted handovers of the same item are combined for counting.
- [ ] Verify the expected physical stock excludes central inventory and includes goods physically held by that seller, including reserved collections.
- [ ] Count stock, cash and Mobile Money records that all match, submit, and acknowledge as the seller. Confirm that the reconciliation closes balanced.
- [ ] Record a stock shortage, such as 18 physically counted against 20 expected.
- [ ] Record a stock surplus, such as 22 physically counted against 20 expected.
- [ ] Record a cash shortage and a cash surplus in separate scenarios.
- [ ] Record and explain a Mobile Money verification difference separately from physical cash.
- [ ] Save a reconciliation draft, close it and reopen it. Verify that the counts and explanations are retained.
- [ ] Change an expected balance and verify the response to stale counts or refresh the expected balances.
- [ ] Attempt to sell, hand over or remit new stock or cash for a seller whose reconciliation is in progress. Check that another seller can keep operating.
- [ ] Have the counted seller dispute a submitted reconciliation and review the issue as an independent resolver.
- [ ] Confirm an approved stock or money difference and verify that the finalized balance updates once.
- [ ] Attempt self-reconciliation when another active manager exists and verify that it is blocked.
- [ ] In a separate training school with exactly one active shop manager, request and start self-reconciliation. Confirm a matching count and inspect the self-reconciliation audit entry.
- [ ] Perform a sole-manager self-reconciliation with explained differences and verify the recorded adjustment and audit entry.
- [ ] Verify that a counted staff member or original counter cannot resolve their own disputed independent count.
- [ ] Run a reconciliation for a cashier with payment activity and no stock responsibility.

## 11. Cash remittances

- [ ] As a seller, remit some collected cash to an authorized office recipient and check the pending remittance count.
- [ ] As a cashier, remit cash received in Shop Office.
- [ ] Verify that cash remains attributed to the sender until the recipient confirms receipt.
- [ ] As the recipient, confirm the physical amount and check that cash responsibility transfers correctly.
- [ ] Report a problem with a remittance amount and check that the sender's balance is preserved until settlement.
- [ ] Verify the displayed available cash to remit and any amount already awaiting receipt.
- [ ] Enter more than the available amount and verify that an immediate error appears and submission is disabled. Correct the amount to the exact maximum and verify that validation clears before submission.
- [ ] Submit a partial remittance and reopen the form. Verify that the pending amount reduces the available cash immediately. Confirm or cancel that remittance and check the resulting balances.
- [ ] Check that MoMo receipts paid directly to the school are excluded from the available physical cash to remit.
- [ ] Resolve any unexplained cash difference through reconciliation. Keep tips separate from shop cash.
- [ ] Attempt to receive your own remittance and verify the permission restriction.
- [ ] Review confirmed and pending remittances and export the remittance history.

## 12. Staff departures and term closure

- [ ] Review a seller's stock, pending handovers, paid collections, outstanding returns and cash before disabling their permission.
- [ ] Request and complete a final reconciliation for a leaving seller.
- [ ] Arrange a hand-back of remaining stock and obtain independent receipt confirmation.
- [ ] Remit remaining cash and obtain the office recipient's confirmation.
- [ ] Disable the seller or cashier permission and verify that they cannot begin new work requiring it.
- [ ] Verify that historical sales, custody and outstanding settlement records remain available.
- [ ] Restore a previously disabled permission and verify that permitted new activities resume.
- [ ] Reconcile each responsible staff member and review unresolved requests before closing the term's shop records.

## 13. Reporting, permissions and audit trail

- [ ] Review Today, Last 7 days, Last 30 days, This term, This year and Custom dates.
- [ ] Review Sales history, Item performance, Inventory, Quarantine, returns, cash remittances and reconciliations.
- [ ] Filter management records by a particular seller, then return to all shop staff.
- [ ] Change the Report type dropdown and verify that only the selected report is visible.
- [ ] Open Generate PDF report and verify the current report is selected initially. Add other sections, generate the PDF and check that only the selected sections appear. Test a single reconciliation report.
- [ ] Export the Accounting CSV and check sale, refund, stock, remittance and reconciliation references.
- [ ] Verify that transfers and remittances are recorded as internal movements rather than additional sales or income.
- [ ] Check that stock receipts are not recorded a second time as an expense by the shop.
- [ ] Check that the audit history identifies the correct actor, action, quantity, date and reference.
- [ ] Test red validation clearing as soon as an invalid form is corrected.
- [ ] Test repeated clicks during a slow dialog opening or payment/stock submission and verify that only one operation is recorded.
- [ ] Verify that pending counts update on the relevant menus and are removed when their corresponding transaction completes.
- [ ] Sign in as another seller and confirm that personal selling, custody and reconciliation records are isolated.

## Suggested end-to-end stock exercise

For a quick quantitative walkthrough, create a training pencil item with 100 units at a selling price of GHS 2.00 each. Use two sellers and one cashier.

| Step | Central | Seller A | Seller B | Quarantine | Total stock |
|---|---:|---:|---:|---:|---:|
| Receive 100 | 100 | 0 | 0 | 0 | 100 |
| Confirm handovers of 30 and 20 | 50 | 30 | 20 | 0 | 100 |
| Seller A sells 5 and releases immediately | 50 | 25 | 20 | 0 | 95 |
| Cashier takes payment for 4 from Seller B | 50 | 25 | 20 | 0 | 95 |
| Seller B releases those 4 | 50 | 25 | 16 | 0 | 91 |
| Approve a return of 2 good pencils from Seller A's sale | 52 | 25 | 16 | 0 | 93 |
| Approve a return of 1 damaged pencil from Seller B's sale | 52 | 25 | 16 | 1 | 94 |
| Restore the damaged pencil at a reduced GHS 1.00 price | 52 + 1 resale | 25 | 16 | 0 | 94 |
| Move 3 original central pencils to quarantine | 49 + 1 resale | 25 | 16 | 3 | 94 |
| Restore 2 at the original GHS 2.00 price | 51 + 1 resale | 25 | 16 | 1 | 94 |
| Seller A hands back 3 confirmed good pencils | 54 + 1 resale | 22 | 16 | 1 | 94 |

At the cashier payment step, four of Seller B's units are reserved, so available stock with Seller B is 16 while physical custody is still 20. Accounting payment of a GHS 4 refund from Seller A's GHS 10 sale changes its status to Partially refunded. The refund payment itself does not change the table's stock balances.

Record any scenario that differs from its expected result along with the affected item or receipt reference before moving to the next test.
