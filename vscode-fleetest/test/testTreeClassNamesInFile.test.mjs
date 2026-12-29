import assert from "node:assert/strict";
import test from "node:test";
import { FleetestTestTree } from "../src/testTree";

test("classNamesInFile: 同じファイルのクラス(空クラスを含む)だけを重複なく返す", () => {
  const tree = Object.create(FleetestTestTree.prototype);
  tree.lastScenarios = [
    { id: "A.one", file: "/w/S.swift" },
    { id: "A.two", file: "/w/S.swift" },
    { id: "B.one", file: "/w/S.swift" },
    { id: "C.one", file: "/w/Other.swift" },
  ];
  tree.lastData = { emptyClasses: [{ className: "D", file: "/w/S.swift" }, { className: "E", file: "/w/Other.swift" }] };
  assert.deepEqual(tree.classNamesInFile("/w/S.swift"), ["A", "B", "D"]);
});
