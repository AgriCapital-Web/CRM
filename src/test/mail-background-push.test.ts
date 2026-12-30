import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";
const readRootFile = (path: string) => readFileSync(new URL("../../" + path, import.meta.url), "utf8");
describe("notifications Mail en arrière-plan", () => {
  it("contrôle les boîtes depuis le worker serveur sans ouverture du module Mail", () => {
    const worker = readRootFile("api/mail-dispatch.ts");
    expect(worker).toContain("pollIncomingMailboxes(client)");
    expect(worker).toContain("mailbox_record_incoming_notifications_worker");
    expect(worker).toContain("inbox_push_checked_at");
  });
  it("marque la notification comme lue lorsqu'un message est ouvert directement", () => {
    expect(readRootFile("api/mail.ts")).toContain("mark_mail_notification_read");
  });
  it("synchronise la lecture des notifications quand une cible précise est consultée directement", () => {
    const hook = readRootFile("src/hooks/useNotifications.tsx");
    expect(hook).toContain("matchesCurrentTarget");
    expect(hook).toContain("workspace_notifications");
  });
});
