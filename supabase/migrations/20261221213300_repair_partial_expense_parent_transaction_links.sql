-- Historical partial payments must remain open for subsequent installments.
-- Preserve every payment's own finance_transactions link; clear only the misleading
-- parent pointer when it points to an already-recorded, valid partial payment.
UPDATE public.finance_expenses AS expense
SET transaction_id = NULL
WHERE expense.status = 'partial'
  AND expense.paid_amount > 0
  AND expense.paid_amount < expense.total_amount
  AND expense.transaction_id IS NOT NULL
  AND EXISTS (
    SELECT 1
    FROM public.finance_expense_payments AS payment
    WHERE payment.expense_id = expense.id
      AND payment.status = 'valide'
      AND payment.transaction_id = expense.transaction_id
      AND payment.amount > 0
  );
