import KeyValueStore from "discourse/lib/key-value-store";

const store = new KeyValueStore("npn_critique_");

function key(year) {
  return `picks-announcement-${year}`;
}

export function announcementSeen(year) {
  return Boolean(store.get(key(year)));
}

export function markAnnouncementSeen(year) {
  store.set({ key: key(year), value: true });
}
