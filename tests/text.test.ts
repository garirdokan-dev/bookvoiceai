import { describe, expect, it } from "vitest";
import { detectLanguage, looksLikeLegacyEncoding, speechLanguage } from "@/lib/text/language";
import { normalizeText, splitLong, splitParagraphs } from "@/lib/text/paragraphs";

describe("detectLanguage", () => {
  it("classifies Bengali, English, mixed and empty text", () => {
    expect(detectLanguage("আমার সোনার বাংলা, আমি তোমায় ভালোবাসি।")).toBe("bn");
    expect(detectLanguage("Where the mind is without fear")).toBe("en");
    expect(detectLanguage("রবীন্দ্রনাথ ঠাকুর wrote Gitanjali in nineteen ten")).toBe("mixed");
    expect(detectLanguage("1234 — !!")).toBe("unknown");
  });

  it("picks the dominant script for speech", () => {
    expect(speechLanguage("রবীন্দ্রনাথ ঠাকুর লিখেছেন Gitanjali")).toBe("bn");
    expect(speechLanguage("The poet রবি wrote many songs")).toBe("en");
    expect(speechLanguage("12345")).toBe("en");
  });
});

describe("looksLikeLegacyEncoding", () => {
  it("flags SutonnyMJ-style garbage but not real text", () => {
    const garbage = "Avgvi †mvbvi evsjv, Avwg †Zvgvq fvjevwm| wPiw`b †Zvgvi AvKvk, †Zvgvi evZvm, Avgvi cÖv‡Y evRvq evuwk| " .repeat(3);
    expect(looksLikeLegacyEncoding(garbage)).toBe(true);
    expect(looksLikeLegacyEncoding("Where the mind is without fear and the head is held high, where knowledge is free.")).toBe(false);
    expect(looksLikeLegacyEncoding("আমার সোনার বাংলা, আমি তোমায় ভালোবাসি। চিরদিন তোমার আকাশ, তোমার বাতাস।")).toBe(false);
  });
});

describe("splitParagraphs", () => {
  it("splits on blank lines and joins wrapped lines", () => {
    const text = "First line of the\nfirst paragraph.\n\nSecond paragraph\ncontinues here.";
    expect(splitParagraphs(text)).toEqual(["First line of the first paragraph.", "Second paragraph continues here."]);
  });

  it("rejoins English hyphenation at line ends", () => {
    expect(splitParagraphs("This is an exam-\nple of hyphenation.")).toEqual(["This is an example of hyphenation."]);
  });

  it("keeps Bengali sentences intact", () => {
    const text = "আমার সোনার বাংলা,\nআমি তোমায় ভালোবাসি।\n\nচিরদিন তোমার আকাশ।";
    expect(splitParagraphs(text)).toEqual(["আমার সোনার বাংলা, আমি তোমায় ভালোবাসি।", "চিরদিন তোমার আকাশ।"]);
  });

  it("splits very long paragraphs at sentence boundaries", () => {
    const sentence = "This sentence is exactly long enough. ";
    const long = sentence.repeat(100);
    const parts = splitLong(long, 400);
    expect(parts.length).toBeGreaterThan(5);
    parts.forEach((p) => expect(p.length).toBeLessThanOrEqual(400));
    expect(parts.join(" ").replace(/\s+/g, " ")).toBe(long.trim().replace(/\s+/g, " "));
  });

  it("normalises whitespace", () => {
    expect(normalizeText("  a\t\tb \r\n\r\n\r\n c  ")).toBe("a b\n\nc");
  });

  it("returns [] for empty text", () => {
    expect(splitParagraphs("   \n\n ")).toEqual([]);
  });
});

describe("mergeBrokenParagraphs (via splitParagraphs)", () => {
  it("re-joins OCR breaks that split a sentence", () => {
    const ocr = "Where words come out from the depth of truth; where tireless striving stretches its arms towards\n\nperfection.\n\nWhere the clear stream of reason has not lost its\n\nway into the dreary desert sand of dead habit.";
    expect(splitParagraphs(ocr)).toEqual([
      "Where words come out from the depth of truth; where tireless striving stretches its arms towards perfection.",
      "Where the clear stream of reason has not lost its way into the dreary desert sand of dead habit.",
    ]);
  });

  it("keeps headings separate from the next paragraph", () => {
    expect(splitParagraphs("Chapter 1\n\nWhere the mind is without fear.")).toEqual(["Chapter 1", "Where the mind is without fear."]);
  });
});
