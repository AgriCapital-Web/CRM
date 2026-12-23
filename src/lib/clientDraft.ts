type DraftRecord = Record<string, unknown>;

export function shouldRestoreNewClientDraft(options: {
  recordId?: string | null;
  isLeadOrProspectConversion?: boolean;
  explicitNewRequest?: boolean;
}): boolean {
  return !options.recordId && !options.isLeadOrProspectConversion && !options.explicitNewRequest;
}

export function isRestorableNewClientDraft(value: unknown, userId: string): boolean {
  if (!userId || !value || typeof value !== "object" || Array.isArray(value)) return false;
  const draft = value as DraftRecord;
  const data = draft.donnees;
  if (draft.created_by !== userId || !data || typeof data !== "object" || Array.isArray(data)) return false;
  if (draft.draft_type !== undefined && draft.draft_type !== null && draft.draft_type !== "new_acquisition") return false;
  const fields = data as DraftRecord;
  const editMarkers = [
    fields.record_id, fields.recordId, fields.existing_client_id, fields.existingClientId,
    fields.existing_acquisition_id, fields.existingAcquisitionId,
    fields.__editing_existing_record, fields.edit_existing,
  ];
  return Object.keys(fields).length > 0 && !editMarkers.some(Boolean);
}
