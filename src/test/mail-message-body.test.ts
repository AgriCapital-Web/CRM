import { describe, expect, it } from "vitest";
import { mailSenderColor } from "@/components/workspace/MailMessageBody";

describe("couleurs des expéditeurs Mail", () => {
  it("produit une couleur stable pour une même adresse", () => {
    expect(mailSenderColor("Contact@Example.com")).toEqual(mailSenderColor("contact@example.com"));
  });

  it("produit des couleurs distinctes pour des adresses différentes usuelles", () => {
    expect(mailSenderColor("alice@example.com")).not.toEqual(mailSenderColor("bob@example.com"));
  });

  it("ne dépend pas du stockage du navigateur", () => {
    const first = mailSenderColor("support@agricapital.ci");
    const second = mailSenderColor("support@agricapital.ci");
    expect(first).toEqual(second);
    expect(first[0]).toMatch(/^hsl\(/);
    expect(first[1]).toMatch(/^hsl\(/);
  });
});
