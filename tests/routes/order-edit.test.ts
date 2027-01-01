import { NextRequest } from "next/server";
import { afterEach, expect, test, vi } from "vitest";
import { PATCH, type OrderData } from "@/app/api/order/edit/route";
import type { Approver } from "@/lib/approvals";
import type { ItemData } from "@/lib/orderItems";

const { createClient, after } = vi.hoisted(() => ({
  createClient: vi.fn(),
  after: vi.fn<(task: () => Promise<void>) => void>(),
}));

vi.mock("next/headers", () => ({ cookies: async () => ({}) }));
vi.mock("next/server", async (importOriginal) => ({
  ...await importOriginal<typeof import("next/server")>(),
  after,
}));
vi.mock("../../utils/supabase/server", () => ({ createClient }));
vi.mock("@/lib/orderActor", () => ({
  getOrderActor: async () => ({ id: "owner", role: "student" }),
}));
vi.mock("@/lib/budget", () => ({ recalculateCategorySpent: async () => null }));

afterEach(() => {
  vi.unstubAllGlobals();
  vi.unstubAllEnvs();
  vi.resetAllMocks();
});

const item = { id: "1", ItemName: "Cable", ItemCost: 10, ItemQuantity: 1, ItemLink: "" };
const items = [{ ...item, ItemQuantity: 2 }];

interface Purchase {
  status: string;
  cost: number;
  requestor: string;
  items: ItemData[];
  approvers: Approver[];
  "slack-thread-id"?: string;
}

function order(status: string): Purchase {
  return {
    status, cost: 10, requestor: "owner", items: [item],
    approvers: [
      { requiredRole: "studentLead", approved: true, approver: "lead" },
      { requiredRole: "mentor", approved: status === "approved", approver: status === "approved" ? "mentor" : "" },
    ],
  };
}

async function edit(existing: Purchase, changes: Omit<OrderData, "id">) {
  let saved: Partial<Purchase> | undefined;
  const purchases = {
    select() { return this; },
    eq() { return this; },
    maybeSingle() { return { data: saved ?? existing }; },
    update(values: Partial<Purchase>) { saved = values; return this; },
  };
  createClient.mockReturnValue({ from: () => purchases });
  after.mockClear();
  const response = await PATCH(new NextRequest("http://localhost/api/order/edit", {
    method: "PATCH",
    body: JSON.stringify({ id: "1", ...changes }),
  }));
  return { response, saved };
}

test.each(["rejected", "onHold", "purchased", "selfPurchased", "recived"])(
  "%s orders reject item and cost edits without writing", async status => {
    for (const changes of [{ items }, { cost: 20 }, { cost: 10, clearApprovers: true }]) {
      const { response, saved } = await edit(order(status), changes);
      expect(response.status).toBe(409);
      expect(saved).toBeUndefined();
    }
  },
);

test.each(["needsAproval", "approved"])("%s orders reset approvals after item changes", async status => {
  const { response, saved } = await edit(order(status), { items });
  expect(response.status).toBe(200);
  expect(saved).toMatchObject({
    status: "needsAproval", cost: 20,
    approvers: [
      { requiredRole: "studentLead", approved: false, approver: "" },
      { requiredRole: "mentor", approved: false, approver: "" },
    ],
  });
});

test("editing an approved order to exactly $250 keeps the lower approval tier", async () => {
  const items = [
    { ...item, ItemCost: 32.13, ItemQuantity: 3 },
    { ...item, id: "2", ItemCost: 153.61 },
  ];
  const { response, saved } = await edit(order("approved"), { items });
  expect(response.status).toBe(200);
  expect(saved?.status).toBe("needsAproval");
  expect(saved?.approvers?.map(a => a.requiredRole)).toEqual(["studentLead", "mentor"]);
});

test("increasing quantity above $250 clears prior approvals and requires all three roles", async () => {
  const part = { ...item, ItemCost: 125, ItemQuantity: 2 };
  const existing = { ...order("approved"), cost: 250, items: [part] };
  const updatedPart = { ...part, ItemQuantity: 3 };

  const { response, saved } = await edit(existing, { items: [updatedPart] });

  expect(response.status).toBe(200);
  expect(saved).toMatchObject({ status: "needsAproval", cost: 375, items: [updatedPart] });
  expect(saved?.approvers).toEqual([
    { requiredRole: "studentLead", approved: false, approver: "" },
    { requiredRole: "mentorLead", approved: false, approver: "" },
    { requiredRole: "president", approved: false, approver: "" },
  ]);
});

test("an edit cannot silently override a hold", async () => {
  const { response, saved } = await edit(order("needsAproval"), { status: "onHold", items });
  expect(response.status).toBe(400);
  expect(saved).toBeUndefined();
});

test("explicit resume and receipt actions still work", async () => {
  for (const [from, status] of [["onHold", "needsAproval"], ["purchased", "recived"]]) {
    const changes = { status, reason: "Confirmed" };
    const { response, saved } = await edit(order(from), changes);
    expect(response.status).toBe(200);
    expect(saved).toEqual(changes);
  }
});

test("consecutive edits each save, reset approvals, and notify Slack", async () => {
  vi.stubEnv("SLACK_BOT_TOKEN", "test-token");
  vi.stubEnv("SLACK_CHANNEL_ID", "test-channel");
  const messages: { url: string; text: string }[] = [];
  vi.stubGlobal("fetch", async (url: string, init: RequestInit) => {
    messages.push({ url, text: JSON.parse(String(init.body)).text });
    return Response.json({ ok: true });
  });
  let existing = { ...order("approved"), "slack-thread-id": "1.0" };

  for (const [changes, line] of [
    [{ ItemQuantity: 2 }, "qty 1 → 2"],
    [{ ItemQuantity: 3 }, "qty 2 → 3"],
    [{ comments: "Use the long one" }, "note updated"],
  ] as const) {
    messages.length = 0;
    const { response, saved } = await edit(existing, { items: [{ ...existing.items[0], ...changes }] });
    expect(response.status).toBe(200);
    expect(saved?.items?.[0]).toMatchObject(changes);
    expect(after).toHaveBeenCalledTimes(1);
    await after.mock.calls[0][0]();
    expect(messages).toContainEqual({
      url: "https://slack.com/api/chat.postMessage",
      text: expect.stringContaining(line),
    });
    expect(messages).toContainEqual(expect.objectContaining({ url: "https://slack.com/api/chat.update" }));

    // The next edit starts from what this one stored.
    existing = { ...existing, ...saved };
  }

  expect(existing).toMatchObject({ status: "needsAproval", cost: 30 });
});
