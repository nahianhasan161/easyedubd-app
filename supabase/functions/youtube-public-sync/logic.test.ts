import assert from "node:assert/strict";
import { test } from "node:test";
import { chunks, copyFinder, flagChanges, titleKey, videoIdOf } from "./logic.ts";

const id = "LxI1vOQJX48";

test("video id from ids and links", () => {
  for (
    const s of [
      id,
      ` ${id} `,
      `https://www.youtube.com/watch?v=${id}&t=3`,
      `https://youtu.be/${id}?si=x`,
      `https://www.youtube-nocookie.com/embed/${id}`,
      `https://m.youtube.com/shorts/${id}`,
      `https://www.youtube.com/live/${id}`,
    ]
  ) assert.equal(videoIdOf(s), id, s);
  for (const s of ["", null, "short", `https://evil.com/watch?v=${id}`, `https://notyoutube.com/watch?v=${id}`]) {
    assert.equal(videoIdOf(s), null, String(s));
  }
});

test("only public opens, and only when automatic is on", () => {
  const lessons = [
    { id: 1, privacy: "public" as const, open: false },
    { id: 2, privacy: "public" as const, open: true },
    { id: 3, privacy: "unlisted" as const, open: true },
    { id: 4, privacy: "unlisted" as const, open: false },
    { id: 5, privacy: "missing" as const, open: true },
    { id: 6, privacy: null, open: true },
  ];
  assert.deepEqual(flagChanges(lessons, true), { open: [1], lock: [3, 5, 6] });
  assert.deepEqual(flagChanges(lessons, false), { open: [], lock: [2, 3, 5, 6] });
});

test("copies match on the same title only", () => {
  const find = copyFinder([
    { id: "a", title: "জৈব এসিড ও ক্ষারক | Lecture-2" },
    { id: "b", title: "জৈব এসিড ও ক্ষারক | Lecture-3" },
    { id: "c", title: "Repeated title" },
    { id: "d", title: "repeated  TITLE" },
    { id: "e", title: "Class 1" },
  ]);
  assert.equal(find("জৈব এসিড ও ক্ষারক |  Lecture-2 "), "a");
  assert.equal(find("জৈব এসিড ও ক্ষারক | Lecture-4"), null);
  assert.equal(find("Repeated title"), null);
  assert.equal(find("Class 1"), null);
  assert.notEqual(titleKey("কি"), titleKey("কা"));
});

test("chunks", () => {
  assert.deepEqual(chunks([1, 2, 3], 2), [[1, 2], [3]]);
  assert.deepEqual(chunks([], 2), []);
});
