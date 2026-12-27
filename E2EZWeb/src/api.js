import { useEffect, useState } from "react";
import { useSearchParams } from "react-router-dom";

/** ページの URL の delay / fail を API へ引き継ぐ(遅延と失敗はこの明示の指定だけで起きる) */
export function useFaults() {
  const [params] = useSearchParams();
  const faults = new URLSearchParams();
  for (const key of ["delay", "fail"]) if (params.get(key)) faults.set(key, params.get(key));
  return faults.toString();
}

/** 通信の失敗は status 0 */
export async function request(url, options) {
  try {
    const r = await fetch(url, options);
    return { status: r.status, body: await r.json() };
  } catch {
    return { status: 0, body: {} };
  }
}

/** url を読む。status は "loading" / 200 / その他。後から届いた古い url の応答は捨てる */
export function useLoad(url) {
  const [result, setResult] = useState({ url, status: "loading", body: null });
  useEffect(() => {
    let current = true;
    request(url).then((r) => { if (current) setResult({ url, ...r }); });
    return () => { current = false; };
  }, [url]);
  return result.url === url ? result : { status: "loading", body: null };
}

export const yen = (n) => n.toLocaleString("ja-JP");
