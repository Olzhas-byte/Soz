// Keeps strangers from spending the owner's money. Lives in memory: nothing about people is written anywhere.
export class Limits {
  #visits = new Map();
  #day = "";
  #spent = 0;

  constructor({ dollarsPerDay = 1, perTenMinutes = 40, perDay = 300, now = Date.now } = {}) {
    Object.assign(this, { dollarsPerDay, perTenMinutes, perDay, now });
  }

  /// Whether this address may ask once more. Counts the request when it may.
  allows(address) {
    this.#turnDay();
    const time = this.now();
    if (this.#spent >= this.dollarsPerDay) return false;
    const visit = this.#visits.get(address) ?? { total: 0, start: time, recent: 0 };
    if (time - visit.start > 10 * 60_000) Object.assign(visit, { start: time, recent: 0 });
    if (visit.total >= this.perDay || visit.recent >= this.perTenMinutes) return false;
    visit.total += 1;
    visit.recent += 1;
    this.#visits.set(address, visit);
    return true;
  }

  spend(dollars) {
    this.#turnDay();
    this.#spent += dollars;
  }

  #turnDay() {
    const day = new Date(this.now()).toISOString().slice(0, 10);
    if (day === this.#day) return;
    this.#day = day;
    this.#spent = 0;
    this.#visits.clear();
  }
}
