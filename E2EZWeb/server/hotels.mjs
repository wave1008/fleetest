// 宿の固定データ。乱数・時刻を使わない(何度読んでも同じ)
const AREAS = ["京都", "箱根", "札幌", "金沢", "那覇"];
const TYPES = ["旅館", "ホテル", "リゾート"];
// 一覧の絵は地域ごと(AREAS と同じ順)
const PHOTOS = ["kyoto", "hakone", "sapporo", "kanazawa", "naha"].map((name) => `/area-${name}.svg`);
export const PAGE_SIZE = 20;

export const HOTELS = Array.from({ length: 45 }, (_, i) => {
  const area = AREAS[i % AREAS.length], n = String(i + 1).padStart(2, "0");
  return {
    id: i + 1,
    name: `${area}${TYPES[i % TYPES.length]} ${n}`,
    area,
    price: i === 0 ? 12000 : 8000 + ((i * 7) % 23) * 500,
    rating: (30 + ((i * 11) % 19)) / 10,
    left: (i % 7) + 1,
    capacity: 2 + (i % 3),
    bath: i % 2 === 0,
    breakfast: i % 3 === 0,
    photo: PHOTOS[i % PHOTOS.length],
  };
});

const ORDER = {
  price_asc: (a, b) => a.price - b.price || a.id - b.id,
  rating_desc: (a, b) => b.rating - a.rating || a.id - b.id,
};

/** 日付は固定データなので結果に影響しない */
export function searchHotels(params) {
  const q = (params.get("q") ?? "").trim();
  const guests = Number(params.get("guests")) || 1;
  const found = HOTELS.filter((h) => h.name.includes(q) && h.capacity >= guests
    && (params.get("bath") !== "1" || h.bath) && (params.get("breakfast") !== "1" || h.breakfast));
  const order = ORDER[params.get("sort")];
  if (order) found.sort(order);
  const offset = Math.max(Number(params.get("offset")) || 0, 0);
  return { total: found.length, hotels: found.slice(offset, offset + PAGE_SIZE) };
}

export const detailOf = (h) => ({
  ...h,
  photos: [["客室", "/room.svg"], ["大浴場", "/room-bath.svg"], ["眺め", "/room-view.svg"]],
  overview: `${h.area}駅から徒歩5分の宿です。チェックインは15時からです。`,
  facility: h.bath ? "大浴場、無料の無線 LAN、駐車場があります。" : "無料の無線 LAN、駐車場があります。",
  reviews: ["部屋が広くて静かでした。", "食事がおいしかったです。"],
  prices: [["平日", h.price], ["休前日", h.price + 3000], ["子供", (h.price * 7) / 10]],
});

/** 予約の入力の検査。画面はこの結果の文をそのまま欄の下に出す */
export function bookingErrors(input) {
  const errors = {};
  const text = (key) => String(input[key] ?? "").trim();
  const hotel = HOTELS.find((h) => h.id === Number(input.hotelId));
  if (!hotel) errors.hotel = "宿が見つかりません";
  if (!text("name")) errors.name = "名前を入力してください";
  if (!text("tel")) errors.tel = "電話番号を入力してください";
  else if (!/^[\d-]+$/.test(text("tel")) || !/^\d{10,11}$/.test(text("tel").replaceAll("-", ""))) errors.tel = "電話番号は10桁か11桁の数字で入力してください";
  if (!text("email")) errors.email = "メールアドレスを入力してください";
  else if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(text("email"))) errors.email = "メールアドレスの形が正しくありません";
  if (!/^\d{4}-\d{2}-\d{2}$/.test(text("date"))) errors.date = "日付を選んでください";
  const guests = Number(input.guests);
  if (hotel && !(guests >= 1 && guests <= hotel.capacity)) errors.guests = `この宿は${hotel.capacity}名までです`;
  if (input.agree !== true) errors.agree = "利用規約への同意が必要です";
  return errors;
}
