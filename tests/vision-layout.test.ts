import { describe, expect, it } from "vitest";
import { annotationToParagraphs, orderBlocks, paragraphText, type VBlock, type VParagraph } from "@/lib/ocr/vision-layout";

function para(words: string[], opts: { lastBreak?: "LINE_BREAK" | "EOL_SURE_SPACE"; hyphenAt?: number } = {}): VParagraph {
  return {
    confidence: 0.9,
    words: words.map((w, wi) => ({
      symbols: [...w].map((ch, ci) => {
        const lastChar = ci === w.length - 1;
        const lastWord = wi === words.length - 1;
        let type: "SPACE" | "LINE_BREAK" | "EOL_SURE_SPACE" | "HYPHEN" | undefined;
        if (lastChar) type = lastWord ? (opts.lastBreak ?? "LINE_BREAK") : wi === opts.hyphenAt ? "HYPHEN" : "SPACE";
        return { text: ch, property: type ? { detectedBreak: { type } } : undefined };
      }),
    })),
  };
}

const box = (x0: number, y0: number, x1: number, y1: number) => ({
  vertices: [
    { x: x0, y: y0 },
    { x: x1, y: y0 },
    { x: x1, y: y1 },
    { x: x0, y: y1 },
  ],
});

describe("paragraphText", () => {
  it("rebuilds words with spaces and joins hyphen breaks", () => {
    expect(paragraphText(para(["Hello", "world."]))).toBe("Hello world.");
    expect(paragraphText(para(["exam", "ple"], { hyphenAt: 0 }))).toBe("example");
    expect(paragraphText(para(["আমার", "সোনার", "বাংলা", "।"]))).toBe("আমার সোনার বাংলা।");
  });
});

describe("annotationToParagraphs", () => {
  it("merges line-level pieces until a sentence ends", () => {
    const block: VBlock = { paragraphs: [para(["The", "quick", "brown"]), para(["fox", "jumps."]), para(["New", "sentence."])] };
    const { paragraphs, confidence } = annotationToParagraphs({ pages: [{ width: 1000, blocks: [block] }] });
    expect(paragraphs).toEqual(["The quick brown fox jumps.", "New sentence."]);
    expect(confidence).toBeCloseTo(0.9);
  });

  it("falls back to plain text when there are no blocks", () => {
    expect(annotationToParagraphs({ text: "One\n\nTwo" }).paragraphs).toEqual(["One", "Two"]);
  });
});

describe("orderBlocks", () => {
  it("reads two columns left then right, with a full-width title first", () => {
    const mk = (id: string, b: ReturnType<typeof box>): VBlock => ({ boundingBox: b, paragraphs: [para([id + "."])] });
    const title = mk("T", box(50, 10, 950, 60));
    const l1 = mk("L1", box(50, 100, 450, 300));
    const r1 = mk("R1", box(550, 100, 950, 300));
    const l2 = mk("L2", box(50, 320, 450, 600));
    const r2 = mk("R2", box(550, 320, 950, 600));
    const ordered = orderBlocks([title, l1, r1, l2, r2], 1000);
    expect(ordered).toEqual([title, l1, l2, r1, r2]);
  });

  it("leaves single-column pages alone", () => {
    const a = { boundingBox: box(50, 10, 950, 100) } as VBlock;
    const b = { boundingBox: box(50, 110, 950, 200) } as VBlock;
    expect(orderBlocks([a, b], 1000)).toEqual([a, b]);
  });
});
