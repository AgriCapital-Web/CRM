update public.finance_expenses set description=replace(description,'140 ha','100 ha'), notes=replace(notes,'140 ha','100 ha') where reference='JO-D02';
update public.finance_transactions set label=replace(label,'140 ha','100 ha'), notes=replace(notes,'140 ha','100 ha') where reference='JO-D02';
