import { describe, expect, it } from "vitest";
import { getPageCount, paginateItems } from "@/lib/pagination";

describe("pagination des listes métier", () => {
  it("découpe une liste en pages stables", () => {
    const rows = [1, 2, 3, 4, 5];
    expect(paginateItems(rows, 0, 2)).toEqual([1, 2]);
    expect(paginateItems(rows, 1, 2)).toEqual([3, 4]);
    expect(paginateItems(rows, 2, 2)).toEqual([5]);
  });

  it("retourne une page vide au-delà de la dernière page", () => {
    expect(paginateItems([1, 2], 4, 2)).toEqual([]);
  });

  it("garde une page minimale pour une liste vide et sécurise les paramètres", () => {
    expect(getPageCount(0, 25)).toBe(1);
    expect(getPageCount(51, 25)).toBe(3);
    expect(paginateItems([1, 2, 3], -2, 0)).toEqual([1]);
  });
});
