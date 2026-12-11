// Демо-данные для скриншотов Saya: люди, переписки, группа, канал, лента, истории.
import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { dirname, join } from 'node:path';
const here = dirname(fileURLToPath(import.meta.url));
const file = (n) => new Blob([readFileSync(join(here, 'media', n))], { type: 'image/jpeg' });

export async function seed(env, call) {
  const people = [
    ['me', 6254951831, 'Жама', 'zhama', 'av2.jpg', 'Создатель Saya ✦'],
    ['amina', 1001, 'Амина Каримова', 'amina_k', 'av5.jpg', 'Дизайнер интерфейсов · Казань'],
    ['timur', 1002, 'Тимур Алиев', 'timur_a', 'av3.jpg', 'iOS-разработчик'],
    ['leila', 1003, 'Лейла', 'leila_sun', 'av1.jpg', 'Фотографирую закаты 🌅'],
    ['dana', 1004, 'Дана Омарова', 'dana_o', 'av6.jpg', 'Путешествую'],
    ['ruslan', 1005, 'Руслан', 'ruslan_dev', null, 'Backend · Cloudflare'],
    ['alina', 1006, 'Алина', 'alina_green', 'av4.jpg', 'Растения и кофе'],
  ];
  const T = {}, U = {}, log = [];
  const tryCall = async (...a) => { try { return await call(...a); } catch (e) { log.push(String(e.message).slice(0, 160)); return null; } };
  for (const [k, id, name, username, av, bio] of people) {
    T[k] = (await call(env, 'POST', '/api/dev/login', { body: { id, name, username } })).token;
    U[k] = id;
    await tryCall(env, 'POST', '/api/me/terms', { token: T[k] });
    await tryCall(env, 'PATCH', '/api/feed/me', { token: T[k], body: { bio } });
    if (av) { const f = new FormData(); f.append('file', file(av), av); await tryCall(env, 'POST', '/api/feed/me/photo', { token: T[k], form: f }); }
  }
  const open = async (a, b) => (await call(env, 'POST', '/api/chats/open', { token: T[a], body: { user_id: U[b] } })).id;
  const say = async (who, chat, text, extra = {}) => tryCall(env, 'POST', `/api/chats/${chat}/messages`, { token: T[who], body: { text, ...extra } });
  const photo = async (who, chat, img, text = '') => { const f = new FormData(); f.append('file', file(img), img); if (text) f.append('text', text); return tryCall(env, 'POST', `/api/chats/${chat}/messages`, { token: T[who], form: f }); };

  const cA = await open('amina', 'me');
  await say('amina', cA, 'Привет! Посмотрела новые экраны Saya 😍');
  await say('me', cA, 'Привет! И как тебе?');
  await say('amina', cA, 'Синий из иконки отлично лёг на пузыри. Стекло в таббаре вообще огонь');
  await photo('amina', cA, 'blue.jpg', 'Палитра для обоев чата');
  await say('me', cA, 'Красиво. Сделаю обоями по умолчанию');
  await say('amina', cA, 'Супер! Вечером скину остальные иконки');

  const cT = await open('timur', 'me');
  await say('me', cT, 'Тимур, сборка IPA прошла?');
  await say('timur', cT, 'Да, всё собралось');
  await say('timur', cT, 'Поставил через Sideloadly, работает отлично 🚀');

  const cL = await open('leila', 'me');
  await say('leila', cL, 'Привет! Помнишь, обещала скинуть закат?');
  await say('me', cL, 'Конечно, жду!');
  await photo('leila', cL, 'sunset.jpg', 'Вот, сегодня в горах');
  await say('me', cL, 'Невероятно! Где это?');
  await say('leila', cL, 'Домбай 🏔');

  const cD = await open('dana', 'me');
  await say('dana', cD, 'Привет из Анталии ☀️');
  await say('me', cD, 'Ого! Покажи море');
  await photo('dana', cD, 'sea.jpg', 'Вот оно 🌊');

  const g = await tryCall(env, 'POST', '/api/chats/group', { token: T.me, body: { kind: 'group', title: 'Команда Saya', about: 'Обсуждаем мессенджер Saya', members: [U.amina, U.timur, U.ruslan, U.alina] } });
  if (g) {
    const gid = g.id || g.chat?.id;
    const f = new FormData(); f.append('file', file('ch1.jpg'), 'ch1.jpg'); await tryCall(env, 'POST', `/api/chats/${gid}/photo`, { token: T.me, form: f });
    await say('ruslan', gid, 'Сервер на Cloudflare задеплоил, всё работает');
    await say('alina', gid, 'Ура! А истории уже можно выкладывать?');
    await say('me', gid, 'Да, и фото, и видео, и кружки');
    await say('timur', gid, 'Голосовые тоже работают 🎙');
  }
  const ch = await tryCall(env, 'POST', '/api/chats/group', { token: T.me, body: { kind: 'channel', title: 'Saya Новости', about: 'Официальный канал мессенджера Saya', members: [U.amina, U.timur, U.leila, U.dana, U.ruslan, U.alina] } });
  if (ch) {
    const cid = ch.id || ch.chat?.id;
    const f = new FormData(); f.append('file', file('ch1.jpg'), 'ch1.jpg'); await tryCall(env, 'POST', `/api/chats/${cid}/photo`, { token: T.me, form: f });
    await photo('me', cid, 'aurora.jpg', '✦ Saya вышла! Чаты, каналы, истории, лента, голосовые и кружки — всё в одном мессенджере для iPhone.');
    await say('me', cid, 'Совет дня: удерживайте сообщение, чтобы поставить реакцию, ответить или переслать его.');
  }

  // лента
  const post = async (who, text, img) => {
    let photos = [];
    if (img) { const f = new FormData(); f.append('file', file(img), img); const u = await tryCall(env, 'POST', '/api/feed/upload', { token: T[who], form: f }); if (u) photos = [u.key]; }
    return tryCall(env, 'POST', '/api/feed/posts', { token: T[who], body: { text, photos } });
  };
  await post('leila', 'Закат в Домбае сегодня 🏔🌅', 'sunset.jpg');
  await post('amina', 'Новые цвета для Saya — что скажете?', 'peach.jpg');
  await post('dana', 'Анталия, море тёплое 🌊', 'sea.jpg');
  await post('ruslan', 'Ночной деплой — лучший деплой', 'city.jpg');
  await post('me', 'Saya уже на iPhone ✦ Пишите, что добавить дальше!', 'aurora.jpg');

  // истории
  const story = async (who, img, caption = '') => { const f = new FormData(); f.append('file', file(img), img); if (caption) f.append('caption', caption); return tryCall(env, 'POST', '/api/stories', { token: T[who], form: f }); };
  await story('me', 'aurora.jpg', 'Saya ✦');
  await story('amina', 'peach.jpg', 'Новые цвета');
  await story('leila', 'sunset.jpg');
  await story('dana', 'sea.jpg', 'Анталия 🌊');
  await story('alina', 'mint.jpg');
  await story('ruslan', 'city.jpg');
  // номера из стандартных контактов симулятора (Kate Bell, Daniel Higgins, John Appleseed) — чтобы «Контакты» нашли людей
  await env.DB.prepare('CREATE TABLE IF NOT EXISTS user_phones (phone TEXT PRIMARY KEY, user_id INTEGER UNIQUE, verified_at INTEGER)').run();
  for (const [ph, id] of [['+5555648583', 1001], ['+5554787672', 1002], ['+8885555512', 1003]])
    await env.DB.prepare('INSERT OR REPLACE INTO user_phones (phone, user_id, verified_at) VALUES (?, ?, ?)').bind(ph, id, Date.now()).run();
  return { users: Object.keys(U).length, errors: log.slice(0, 12) };
}
