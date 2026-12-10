// Демо-данные Saya: люди, переписки, группа, каналы, истории, коллекционные имена.
// Используются для скриншотов в облачной сборке и для локальной проверки сервера.
import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { dirname, join } from 'node:path';

const here = dirname(fileURLToPath(import.meta.url));
const img = n => readFileSync(join(here, 'media', n));

export async function seed(env, call) {
  const db = env.DB;
  const login = async (tg_id, name) => (await call(env, 'POST', '/auth/dev', { body: { tg_id, name } })).token;
  const up = async (t, file) => (await call(env, 'POST', '/media?w=900&h=1600', { token: t, raw: img(file) })).id;
  const upAv = async (t, file) => (await call(env, 'POST', '/media?w=512&h=512', { token: t, raw: img(file) })).id;

  const people = [
    ['me', 6254951831, 'Жама', 'zhama', 'av2.jpg', 'Создатель Saya ✦'],
    ['amina', 1001, 'Амина Каримова', 'amina_k', 'av5.jpg', 'Дизайнер интерфейсов · Казань'],
    ['timur', 1002, 'Тимур Алиев', 'timur', 'av3.jpg', 'iOS-разработчик'],
    ['leila', 1003, 'Лейла', 'leila_sun', 'av1.jpg', 'Фотографирую закаты 🌅'],
    ['marat', 1004, 'Марат Хасанов', 'marat_h', null, ''],
    ['alina', 1005, 'Алина', 'alina_green', 'av4.jpg', 'Растения и кофе'],
    ['ruslan', 1006, 'Руслан', 'ruslan_dev', null, 'Backend · Cloudflare'],
    ['dana', 1007, 'Дана Омарова', 'dana_o', 'av6.jpg', 'Путешествую'],
    ['artem', 1008, 'Артём', 'artem_m', null, ''],
  ];
  const T = {}, U = {};
  for (const [k, tg, name, uname, av, bio] of people) {
    T[k] = await login(tg, name);
    const patch = { bio };
    if (av) patch.photo = await upAv(T[k], av);
    const me = await call(env, 'PATCH', '/me', { token: T[k], body: patch });
    await call(env, 'POST', '/username', { token: T[k], body: { username: uname } });
    U[k] = me.id;
  }
  await db.prepare('UPDATE users SET verified=1 WHERE id=?').bind(U.me).run();
  await call(env, 'POST', '/admin/coins', { token: T.me, body: { user_id: U.me, amount: 2500, reason: 'Стартовый бонус' } });

  // контакты
  for (const k of ['amina', 'timur', 'leila', 'marat', 'alina', 'ruslan', 'dana', 'artem']) {
    await call(env, 'POST', '/contacts', { token: T.me, body: { user_id: U[k] } });
    await call(env, 'POST', '/contacts', { token: T[k], body: { user_id: U.me } });
  }

  const say = async (who, chat, text, extra = {}) => (await call(env, 'POST', `/chats/${chat}/messages`, { token: T[who], body: { text, ...extra } })).id;
  const dm = async (a, b) => (await call(env, 'POST', '/chats/private', { token: T[a], body: { user_id: U[b] } })).id;
  const H = 3600_000, MIN = 60_000;
  const back = async (chat, agoList) => {
    const rows = (await db.prepare('SELECT id FROM messages WHERE chat_id=? ORDER BY id').bind(chat).all()).results;
    const t = Date.now();
    for (let i = 0; i < rows.length; i++) {
      const ago = agoList[Math.min(i, agoList.length - 1)];
      await db.prepare('UPDATE messages SET at=?, updated=? WHERE id=?').bind(t - ago, t - ago, rows[i].id).run();
    }
  };

  // Амина — дизайн Saya
  const cA = await dm('amina', 'me');
  await say('amina', cA, 'Привет! Посмотрела новые экраны Saya 😍');
  await say('me', cA, 'Привет! И как тебе?');
  await say('amina', cA, 'Синий градиент из иконки отлично лёг на пузыри сообщений. Стекло в таббаре вообще огонь');
  const phA = await up(T.amina, 'blue.jpg');
  await say('amina', cA, 'Вот палитра, которую я собрала для обоев чата', { media_id: phA });
  const qA = await say('me', cA, 'Красиво. Добавлю как обои по умолчанию');
  await say('amina', cA, 'Супер! И давай сделаем истории как в Telegram — с кольцом вокруг аватарки', { reply_to: qA });
  await say('me', cA, 'Уже сделал ✦ Посмотри мою историю');
  await say('amina', cA, 'Смотрю! Вечером скину остальные иконки');
  await back(cA, [26 * H, 26 * H - 2 * MIN, 26 * H - 5 * MIN, 26 * H - 6 * MIN, 25 * H, 3 * H, 2 * H, 8 * MIN]);

  // Тимур — непрочитанные
  const cT = await dm('timur', 'me');
  await say('me', cT, 'Тимур, сборка IPA прошла?');
  await say('timur', cT, 'Да, всё собралось за 12 минут');
  await say('timur', cT, 'Поставил через Sideloadly, работает отлично 🚀');
  await say('timur', cT, 'Скинь, пожалуйста, ссылку на репозиторий Saya-IPA');
  await back(cT, [50 * MIN, 30 * MIN, 29 * MIN, 21 * MIN]);

  // Лейла — фото заката
  const cL = await dm('leila', 'me');
  const phL = await up(T.leila, 'sunset.jpg');
  await say('leila', cL, 'Смотри, какой закат сегодня был в горах', { media_id: phL });
  await say('me', cL, 'Невероятно! Где это?');
  await say('leila', cL, 'Домбай. Выложу в канал «Закаты мира»');
  await back(cL, [5 * H, 4 * H, 4 * H - 3 * MIN]);
  await call(env, 'POST', `/chats/${cL}/read`, { token: T.me, body: {} });

  // Марат
  const cM = await dm('marat', 'me');
  await say('marat', cM, 'Завтра созвон в 11?');
  await say('me', cM, 'Да, в 11 удобно 👍');
  await back(cM, [30 * H, 29 * H]);
  await call(env, 'POST', `/chats/${cM}/read`, { token: T.marat, body: {} });

  // Дана
  const cD = await dm('dana', 'me');
  const phD = await up(T.dana, 'sea.jpg');
  await say('dana', cD, 'Привет из Анталии ☀️', { media_id: phD });
  await say('dana', cD, 'Море тёплое, приезжай!');
  await back(cD, [3 * 24 * H, 3 * 24 * H - MIN]);
  await call(env, 'POST', `/chats/${cD}/read`, { token: T.me, body: {} });

  // Группа
  const g = await call(env, 'POST', '/chats', { token: T.me, body: { kind: 'group', title: 'Команда Saya', about: 'Обсуждаем мессенджер Saya', members: [U.amina, U.timur, U.ruslan, U.alina], photo: await upAv(T.me, 'ch1.jpg') } });
  await say('ruslan', g.id, 'Сервер на Cloudflare задеплоил, всё работает');
  await say('alina', g.id, 'Ура! А истории уже можно выкладывать?');
  await say('me', g.id, 'Да, и фото, и текстовые с градиентом');
  const gq = await say('timur', g.id, 'Я добавил юзернеймы: проверка имени прямо при вводе, как в Telegram');
  await say('amina', g.id, 'Отлично! Коллекционные имена тоже будут?', { reply_to: gq });
  await say('me', g.id, 'Уже есть 🙂 Можно купить @nova за монеты Saya');
  await say('ruslan', g.id, 'Огонь 🔥');
  await back(g.id, [6 * H, 2 * H, 2 * H - MIN, 2 * H - 2 * MIN, 90 * MIN, 80 * MIN, 70 * MIN, 12 * MIN]);
  const gm = (await db.prepare('SELECT id FROM messages WHERE chat_id=? ORDER BY id DESC LIMIT 2').bind(g.id).all()).results;
  await call(env, 'POST', `/messages/${gm[1].id}/react`, { token: T.timur, body: { emoji: '🔥' } });
  await call(env, 'POST', `/messages/${gm[1].id}/react`, { token: T.amina, body: { emoji: '🔥' } });
  await call(env, 'POST', `/messages/${gm[1].id}/react`, { token: T.alina, body: { emoji: '❤️' } });
  await call(env, 'POST', `/chats/${g.id}/read`, { token: T.me, body: { up_to: gm[1].id } });

  // Каналы
  const ch = await call(env, 'POST', '/chats', { token: T.me, body: { kind: 'channel', title: 'Saya Новости', about: 'Официальный канал мессенджера Saya. Обновления, советы и новые функции.', username: 'saya_news', photo: await upAv(T.me, 'ch1.jpg') } });
  await db.prepare('UPDATE chats SET verified=1 WHERE id=?').bind(ch.id).run();
  for (const k of ['amina', 'timur', 'leila', 'marat', 'alina', 'ruslan', 'dana', 'artem']) await call(env, 'POST', `/chats/${ch.id}/join`, { token: T[k] });
  const p1 = await up(T.me, 'aurora.jpg');
  await say('me', ch.id, '✦ Saya 1.0 вышла!\n\nЧаты, группы, каналы, истории и имена пользователей — всё в одном быстром мессенджере для iPhone.', { media_id: p1 });
  const post2 = await say('me', ch.id, 'Совет дня: удерживайте сообщение, чтобы поставить реакцию, ответить, переслать или закрепить его.');
  const post3 = await say('me', ch.id, 'Новое: коллекционные имена. Короткие и красивые @имена теперь можно купить за монеты Saya в разделе «Настройки → Имя пользователя».');
  await back(ch.id, [2 * 24 * H, 2 * 24 * H, 20 * H, 40 * MIN]);
  for (const [k, e] of [['amina', '❤️'], ['timur', '🔥'], ['leila', '❤️'], ['dana', '🎉'], ['alina', '❤️']]) {
    await call(env, 'POST', `/messages/${post3}/react`, { token: T[k], body: { emoji: e } });
    await call(env, 'GET', `/chats/${ch.id}/messages`, { token: T[k] });
  }
  await call(env, 'POST', `/messages/${post2}/react`, { token: T.marat, body: { emoji: '👍' } });

  const ch2 = await call(env, 'POST', '/chats', { token: T.leila, body: { kind: 'channel', title: 'Закаты мира', about: 'Самые красивые закаты со всего мира. Присылайте свои!', username: 'sunsets', photo: await upAv(T.leila, 'ch2.jpg') } });
  for (const k of ['me', 'amina', 'dana', 'artem']) await call(env, 'POST', `/chats/${ch2.id}/join`, { token: T[k] });
  await say('leila', ch2.id, 'Домбай, сегодня вечером 🏔', { media_id: await up(T.leila, 'sunset.jpg') });
  await say('leila', ch2.id, 'Анталия — фото от подписчицы Даны 🌊', { media_id: await up(T.leila, 'sea.jpg') });
  await say('leila', ch2.id, 'Огни ночного города', { media_id: await up(T.leila, 'city.jpg') });
  await back(ch2.id, [5 * H, 3 * H, 55 * MIN]);

  const ch3 = await call(env, 'POST', '/chats', { token: T.alina, body: { kind: 'channel', title: 'Зелёный дом', about: 'Растения, уход и уют', username: 'green_home', photo: await upAv(T.alina, 'ch3.jpg') } });
  await say('alina', ch3.id, 'Монстера любит рассеянный свет и полив раз в неделю 🌿');
  const g2 = await call(env, 'POST', '/chats', { token: T.dana, body: { kind: 'group', title: 'Путешествия ✈️', about: 'Делимся маршрутами', username: 'travel_chat', photo: await upAv(T.dana, 'av6.jpg') } });
  await say('dana', g2.id, 'Кто летит в Стамбул в январе?');

  // Избранное
  const saved = (await call(env, 'POST', '/chats/saved', { token: T.me })).id;
  await say('me', saved, 'Идеи для Saya:\n• папки чатов\n• голосовые\n• звонки');
  await say('me', saved, 'https://github.com/broot-ai/Saya-IPA');
  await back(saved, [7 * 24 * H, 6 * 24 * H]);

  // Истории
  const story = async (who, body, ago) => {
    const r = await call(env, 'POST', '/stories', { token: T[who], body });
    await db.prepare('UPDATE stories SET at=?, expires=? WHERE id=?').bind(Date.now() - ago, Date.now() - ago + 24 * H, r.id).run();
    return r.id;
  };
  const s1 = await story('me', { media_id: await up(T.me, 'aurora.jpg'), text: 'Saya уже на iPhone ✦' }, 3 * H);
  await story('amina', { media_id: await up(T.amina, 'peach.jpg'), text: 'Новые цвета для Saya' }, 5 * H);
  await story('amina', { text: 'Дизайн — это не как выглядит, а как работает', bg: 2 }, 2 * H);
  await story('leila', { media_id: await up(T.leila, 'sunset.jpg') }, 6 * H);
  await story('dana', { media_id: await up(T.dana, 'sea.jpg'), text: 'Анталия 🌊' }, 9 * H);
  await story('timur', { text: 'Сборка №42 прошла без ошибок 🚀', bg: 0 }, 1 * H);
  await story('alina', { media_id: await up(T.alina, 'mint.jpg') }, 12 * H);
  await story('ruslan', { media_id: await up(T.ruslan, 'city.jpg'), text: 'Ночной деплой' }, 7 * H);
  for (const k of ['amina', 'timur', 'leila', 'dana']) await call(env, 'POST', `/stories/${s1}/view`, { token: T[k] });
  await call(env, 'POST', `/stories/${s1}/react`, { token: T.amina, body: { emoji: '❤️' } });
  // одну историю я уже посмотрел
  const ls = (await db.prepare('SELECT id FROM stories WHERE user_id=?').bind(U.alina).all()).results;
  for (const s of ls) await call(env, 'POST', `/stories/${s.id}/view`, { token: T.me });

  // Коллекционные имена
  for (const [u, price] of [['nova', 900], ['moon', 2000], ['star', 1500], ['sky', 3000], ['blue', 1200], ['wave', 800]]) {
    await call(env, 'POST', '/admin/collectibles', { token: T.me, body: { username: u, price } });
  }
  await call(env, 'POST', '/collectibles/nova/buy', { token: T.me });
  await call(env, 'POST', '/admin/coins', { token: T.me, body: { user_id: U.amina, amount: 2500 } });
  await call(env, 'POST', '/collectibles/wave/buy', { token: T.amina });

  // онлайн-статусы
  const t = Date.now();
  await db.prepare('UPDATE users SET last_seen=?').bind(t - 2 * H).run();
  for (const k of ['amina', 'timur', 'me']) await db.prepare('UPDATE users SET last_seen=? WHERE id=?').bind(t + 365 * 24 * H, U[k]).run();
  await db.prepare('UPDATE users SET last_seen=? WHERE id=?').bind(t - 15 * MIN, U.leila).run();

  return { users: Object.keys(U).length, me: U.me, chats: { amina: cA, timur: cT, leila: cL, group: g.id, channel: ch.id, sunsets: ch2.id, saved }, story: s1 };
}
