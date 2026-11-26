import { describe, expect, it } from "vitest";
import { createBookSchema, isOwnedPath, storagePaths } from "@/lib/validation/books";
import { safeRedirectPath } from "@/lib/utils/safe-redirect";
import { signupSchema } from "@/lib/validation/auth";
import { rateLimit } from "@/lib/utils/rate-limit";
import { progressSchema } from "@/lib/validation/reading";

const uid = "11111111-1111-1111-1111-111111111111";
const bid = "22222222-2222-2222-2222-222222222222";

describe("upload validation", () => {
  it("accepts a valid PDF and rejects oversize files", () => {
    expect(createBookSchema.safeParse({ sourceType: "pdf", title: "Book", file: { name: "a.pdf", size: 1000, type: "application/pdf" } }).success).toBe(true);
    expect(createBookSchema.safeParse({ sourceType: "pdf", title: "Book", file: { name: "a.pdf", size: 200 * 1024 * 1024, type: "application/pdf" } }).success).toBe(false);
  });
  it("rejects unsupported image types and empty sets", () => {
    expect(createBookSchema.safeParse({ sourceType: "images", title: "B", files: [{ name: "a.gif", size: 10, type: "image/gif" }] }).success).toBe(false);
    expect(createBookSchema.safeParse({ sourceType: "images", title: "B", files: [] }).success).toBe(false);
  });
  it("requires a title", () => {
    expect(createBookSchema.safeParse({ sourceType: "images", title: "  ", files: [{ name: "a.jpg", size: 10, type: "image/jpeg" }] }).success).toBe(false);
  });
});

describe("storage paths", () => {
  it("are scoped to the user and book", () => {
    expect(storagePaths.pageImage(uid, bid, 7, "jpg")).toBe(`${uid}/${bid}/pages/0007.jpg`);
    expect(isOwnedPath(storagePaths.cover(uid, bid), uid, bid)).toBe(true);
    expect(isOwnedPath(`${uid}/${bid}/../other/x.jpg`, uid, bid)).toBe(false);
    expect(isOwnedPath(`33333333-3333-3333-3333-333333333333/${bid}/x.jpg`, uid, bid)).toBe(false);
  });
});

describe("safeRedirectPath", () => {
  it("blocks open redirects", () => {
    expect(safeRedirectPath("/library?q=x")).toBe("/library?q=x");
    expect(safeRedirectPath("https://evil.com")).toBe("/dashboard");
    expect(safeRedirectPath("//evil.com")).toBe("/dashboard");
    expect(safeRedirectPath("/\\evil.com")).toBe("/dashboard");
    expect(safeRedirectPath(undefined)).toBe("/dashboard");
  });
});

describe("auth validation", () => {
  it("enforces password rules and matching confirmation", () => {
    const base = { fullName: "A", email: "a@b.co", password: "abcdefg1", confirmPassword: "abcdefg1" };
    expect(signupSchema.safeParse(base).success).toBe(true);
    expect(signupSchema.safeParse({ ...base, password: "short1", confirmPassword: "short1" }).success).toBe(false);
    expect(signupSchema.safeParse({ ...base, password: "allletters", confirmPassword: "allletters" }).success).toBe(false);
    expect(signupSchema.safeParse({ ...base, confirmPassword: "different1" }).success).toBe(false);
  });
});

describe("progress validation", () => {
  it("rejects negative positions", () => {
    expect(progressSchema.safeParse({ bookId: bid, currentPage: 0, currentParagraph: 0 }).success).toBe(false);
    expect(progressSchema.safeParse({ bookId: bid, currentPage: 3, currentParagraph: 2, playbackPosition: 12.5 }).success).toBe(true);
  });
});

describe("rateLimit", () => {
  it("blocks after the limit within the window", () => {
    const key = `t-${Math.random()}`;
    const results = Array.from({ length: 4 }, () => rateLimit(key, { limit: 3, windowMs: 10_000 }).ok);
    expect(results).toEqual([true, true, true, false]);
  });
});
