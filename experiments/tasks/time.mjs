// Finds the time words in a phrase with plain rules. Prototype of the code the app would use.
const day = "понедельник\\p{L}*|вторник\\p{L}*|сред[аеуы]|четверг\\p{L}*|пятниц\\p{L}*|суббот\\p{L}*|воскресень\\p{L}*|выходны\\p{L}*";
const month = "январ\\p{L}*|феврал\\p{L}*|март[аеу]?|апрел\\p{L}*|ма[йяе]|июн\\p{L}*|июл\\p{L}*|август\\p{L}*|сентябр\\p{L}*|октябр\\p{L}*|ноябр\\p{L}*|декабр\\p{L}*";
const number = "\\d{1,2}(?:[:.]\\d{2})?|час|два|двух|три|тр[её]х|четыре|четыр[её]х|пять|пяти|шесть|шести|семь|семи|восемь|восьми|девять|девяти|десять|десяти|одиннадцать|одиннадцати|двенадцать|двенадцати|полдень|полночь|обед\\p{L}*";
const part = "утра|дня|вечера|ночи";
const prep = "(?:(?:до|к|ко|в|во|на|по|после|с|со|не позже|около)\\s+)?";
const patterns = [
  `(?:до\\s+|к\\s+|на\\s+)?(?:сегодня|завтра|послезавтра)`,
  `утром|дн[её]м|вечером|ночью|летом|зимой|весной|осенью`,
  `кажд\\p{L}+\\s+(?:${day}|утро|день|вечер|недел\\p{L}*|месяц)`,
  `через\\s+(?:\\p{L}+\\s+|\\d+\\s+)?(?:минут\\p{L}*|час\\p{L}*|день|дн\\p{L}+|недел\\p{L}*|месяц\\p{L}*|год\\p{L}*|полчаса)`,
  `${prep}(?:следующ|эт|ближайш)\\p{L}+\\s+(?:${day}|недел\\p{L}*|месяц\\p{L}*|год\\p{L}*)`,
  `(?:до|к|в)\\s+кон\\p{L}+\\s+(?:дня|недели|месяца|года)`,
  `${prep}(?:\\d{1,2}|\\p{L}+(?:ого|его|ому))\\s+(?:числ\\p{L}*|${month})`,
  `(?:до|к|в|на|с)\\s+(?:${month})`,
  `${prep}(?:${day})`,
  `(?:до|к|в|после|около|с)\\s+(?:${number})(?:\\s+час\\p{L}*)?(?:\\s+(?:${part}))?`,
  // English
  `(?:by\\s+|until\\s+|before\\s+)?(?:today|tonight|tomorrow)(?:\\s+(?:morning|afternoon|evening))?`,
  `(?:(?:on|by|until|before)\\s+)?(?:(?:this|next)\\s+)?(?:(?:mon|tues|wednes|thurs|fri|satur|sun)day|weekend)`,
  `(?:this|next)\\s+(?:week|month|year)`,
  `(?:at|by|before|until)\\s+(?:\\d{1,2}(?::\\d{2})?|one|two|three|four|five|six|seven|eight|nine|ten|eleven|twelve)`,
  // Kazakh
  `ертең|бүгін|бүрсігүні|таңертең|кешке|(?:дүйсенбі|сейсенбі|сәрсенбі|бейсенбі|жұма|сенбі|жексенбі)\\p{L}*(?:\\s+дейін|\\s+бұрын)?|сағат\\s+\\p{L}+`,
];
const time = new RegExp(`(?<![\\p{L}\\d])(?:${patterns.join("|")})(?![\\p{L}\\d])`, "giu");

export function findTime(phrase) {
  // "On Wednesday, no wait, on Thursday": only what follows the correction counts.
  const parts = phrase.split(/(?<!\p{L})(?:нет|точнее|вернее|то есть)(?!\p{L})/iu);
  const last = parts.at(-1).match(time);
  return (last ?? phrase.match(time) ?? []).join(" ").toLowerCase();
}
