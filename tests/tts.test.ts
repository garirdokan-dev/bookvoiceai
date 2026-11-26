import { describe, expect, it } from "vitest";
import { chunkForTts, prepareSpeechText } from "@/lib/tts/chunking";
import { DEFAULT_VOICE, VOICES, findVoice, voicesFor } from "@/lib/tts/voices";

const bytes = (s: string) => new TextEncoder().encode(s).length;

describe("chunkForTts", () => {
  it("keeps short text as one chunk", () => {
    expect(chunkForTts("Hello world.")).toEqual(["Hello world."]);
  });

  it("splits long Bengali text under the byte limit (3 bytes per char)", () => {
    const sentence = "আমার সোনার বাংলা, আমি তোমায় ভালোবাসি। ";
    const text = sentence.repeat(120);
    const chunks = chunkForTts(text, 4500);
    expect(chunks.length).toBeGreaterThan(1);
    chunks.forEach((c) => expect(bytes(c)).toBeLessThanOrEqual(4500));
    expect(chunks.join(" ").replace(/\s+/g, " ")).toBe(prepareSpeechText(text));
  });

  it("splits a single huge sentence by words", () => {
    const text = "word ".repeat(3000);
    const chunks = chunkForTts(text, 1000);
    chunks.forEach((c) => expect(bytes(c)).toBeLessThanOrEqual(1000));
  });

  it("cleans control characters and stray symbols", () => {
    expect(prepareSpeechText("a\u0007b | c__d")).toBe("a b c d");
  });
});

describe("voices", () => {
  it("has male and female voices for both languages", () => {
    for (const lang of ["bn", "en"] as const) {
      const vs = voicesFor(lang);
      expect(vs.some((v) => v.gender === "male")).toBe(true);
      expect(vs.some((v) => v.gender === "female")).toBe(true);
    }
  });
  it("defaults exist in the catalogue", () => {
    expect(findVoice(DEFAULT_VOICE.bn)?.language).toBe("bn");
    expect(findVoice(DEFAULT_VOICE.en)?.language).toBe("en");
    expect(new Set(VOICES.map((v) => v.name)).size).toBe(VOICES.length);
  });
});
