import { expect, test } from "vitest";
import { approve, createApprovers, withdraw } from "@/lib/approvals";
import { getCost } from "@/lib/orderItems";
import { canApproveRole } from "@/lib/orderPolicy";
import { item } from "./item";

const low = ["studentLead", "mentor"];
const high = ["studentLead", "mentorLead", "president"];

test.each([
    [249.99, low], [250, low], [250.01, high],
] as const)("generates pending approval slots at $%s", (cost, roles) => {
    expect(createApprovers(cost, "u", null)).toEqual(roles.map(requiredRole => ({
        requiredRole, approved: false, approver: "",
    })));
});

// 3 × $32.13 + $153.61 = $250.00, exactly at the lower-tier limit.
test.each([[153.61, low], [153.62, high]] as const)(
    "approval eligibility uses the total in cents for 3 × $32.13 plus $%s", (price, roles) => {
        const items = [
            { ...item, ItemCost: 32.13, ItemQuantity: 3 },
            { ...item, id: "2", ItemCost: price, ItemQuantity: 1 },
        ];
        const total = getCost(items);
        const slots = createApprovers(total, "u", null);
        expect(slots.map(a => a.requiredRole)).toEqual(roles);
        expect(canApproveRole("president", "studentLead", total, slots)).toBe(roles === low);
    },
);

test.each([false, true])("a stored president slot prevents student lead substitution (approved: %s)", approved => {
    // Older orders could receive three slots before totals were rounded to cents.
    const total = 3 * 32.13 + 153.61;
    const slots = [
        { requiredRole: "studentLead", approved: false },
        { requiredRole: "mentorLead", approved: false },
        { requiredRole: "president", approved },
    ];
    expect(canApproveRole("president", "studentLead", total, slots)).toBe(false);
    expect(canApproveRole("studentLead", "studentLead", total, slots)).toBe(true);
    expect(canApproveRole("president", "president", total, slots)).toBe(true);
});

test("item quantity determines the approval tier for a $125 part", () => {
    const part = { ...item, ItemCost: 125 };
    expect(createApprovers(getCost([part]), "u", null).map(a => a.requiredRole)).toEqual(low);
    const threeParts = createApprovers(getCost([{ ...part, ItemQuantity: 3 }]), "u", null);
    expect(threeParts.map(a => a.requiredRole)).toEqual(high);
    expect(threeParts.some(a => a.approved)).toBe(false);
});

test.each([
    [250, "president", "studentLead"],
    [251, "president", "president"],
    [250, "mentorLead", "mentor"],
    [251, "mentorLead", "mentorLead"],
    [250, "programDirector", "mentor"],
    [251, "programDirector", "mentorLead"],
    [250, "mentor", "mentor"],
    [251, "mentor", null],
    [251, "studentLead", "studentLead"],
    [250, "student", null],
] as const)("requester at $%s with role %s", (total, role, expected) => {
    const slots = createApprovers(total, "u", role);
    expect(slots.filter(a => a.approved)).toEqual(expected ?
        [{ requiredRole: expected, approved: true, approver: "u" }] : []);
});

const pending = "needsAproval";
const empty = createApprovers(100, "a", null);
const partial = createApprovers(100, "a", "studentLead");
const complete = partial.map(slot =>
    slot.requiredRole === "mentor" ? { ...slot, approved: true, approver: "b" } : slot
);

test("only the final approval advances the order", () => {
    expect(approve(pending, empty, "studentLead", "a")).toEqual({
        updatedApprovers: partial, newStatus: pending, allApproved: false,
    });
    expect(approve(pending, partial, "mentor", "b")).toEqual({
        updatedApprovers: complete, newStatus: "approved", allApproved: true,
    });
    expect(empty.find(slot => slot.requiredRole === "studentLead")?.approved).toBe(false);
});

test("approval preserves the input slot order", () => {
    const result = approve(pending, [...partial].reverse(), "mentor", "b");
    expect(result).toMatchObject({ updatedApprovers: [...complete].reverse() });
});

test("high-cost orders stay pending until all three roles approve", () => {
    let slots = createApprovers(251, "u", null);
    for (const [index, role] of high.entries()) {
        const result = approve(pending, slots, role, role + "-id");
        if (typeof result === "string") throw new Error(result);
        const final = index === 2;
        expect(result.allApproved).toBe(final);
        expect(result.newStatus).toBe(final ? "approved" : pending);
        slots = result.updatedApprovers;
        expect(slots.filter(a => a.approved).map(a => a.approver))
            .toEqual(high.slice(0, index + 1).map(r => r + "-id"));
    }
});

test("rejects repeat approvals, unmatched slots and noncanonical stages", () => {
    expect(approve(pending, partial, "studentLead", "b")).toBe("no-slot");
    expect(approve(pending, partial, "president", "b")).toBe("no-slot");
    expect(approve("needsApproval", partial, "mentor", "b")).toBe("wrong-stage");
    expect(approve("approved", complete, "mentor", "b")).toBe("wrong-stage");
});

test.each([pending, "needsApproval", "approved"])("withdrawal from %s", status => {
    expect(withdraw(status, status === "approved" ? complete : partial, "studentLead", "a")).toEqual({
        newStatus: status === "approved" ? pending : status,
        updatedApprovers: (status === "approved" ? complete : empty).map(slot =>
            slot.requiredRole === "studentLead" ? { ...slot, approved: false, approver: "" } : slot
        ),
    });
});

test("withdrawal requires a matching approved slot, valid stage and original approver", () => {
    expect(withdraw("purchased", complete, "mentor", "b")).toMatchObject({ status: 409 });
    expect(withdraw(pending, null, "mentor", "b")).toMatchObject({ status: 404 });
    expect(withdraw(pending, partial, "mentor", "b")).toMatchObject({ status: 409 });
    expect(withdraw(pending, partial, "studentLead", "b")).toMatchObject({ status: 403 });
});

test("a missing approver ID cannot authorize withdrawal", () => {
    const slots = [{ requiredRole: "mentor", approved: true }];
    expect(withdraw("approved", slots, "mentor", "b")).toMatchObject({ status: 403 });
});
