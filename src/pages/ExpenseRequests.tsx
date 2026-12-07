import MainLayout from "@/components/layout/MainLayout";
import ExpenseApprovals from "@/components/finance/ExpenseApprovals";

export default function ExpenseRequests() {
  return <MainLayout><div className="mx-auto w-full max-w-6xl min-w-0 space-y-4 p-3 sm:p-5"><ExpenseApprovals /></div></MainLayout>;
}
