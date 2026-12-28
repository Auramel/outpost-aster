"""Compact tables for the director. Full precision and more cuts in .move.json."""
from collections import Counter


def tables(result):
    def f(x):
        if x is None:
            return '—'
        return f'{x:.4f}'.replace('.', ',') if isinstance(x, float) else str(x)
    lines = []
    def line(*cells):
        lines.append('| ' + ' | '.join(map(f, cells)) + ' |')
    def table(title, header):
        lines.extend(['', '## ' + title, ''])
        line(*header)
        line(*['---'] * len(header))

    meta, s = result['release'], result['summary']
    lines.extend([f"# HQ-12 · движение · {meta['run']}",
                  '', f"Диагностика A, ключ 71. Шагов {s['ticks']}, время за 960 шагов {f(meta['normalized'])} с. "
                  f"Средняя частота {f(meta['fps'])}, p95/p99 {f(meta['p95'])}/{f(meta['p99'])} мс. "
                  f"Отклонение внешнего таймера {f(meta['clock_error_ms'])} мс. RSS {meta['rss']} МиБ.",
                  '', 'Затраты относятся к этому диагностическому окну. Вложенные интервалы не складываются.'])
    timing = ['Вызовы', 'Особей/шаг', 'Вызовов/особь за шаг', 'мкс/вызов', 'p50/p95/p99, мкс', 'мс/шаг']
    def metric(b):
        return [b['calls'], b['actors_step'], b['calls_actor_step'], b['us_call'],
                '/'.join(map(str, b['p50_p95_p99_us'])) if b['p50_p95_p99_us'] else None, b['ms_step']]
    table('Полное движение по виду', ['Вид', 'Активных/шаг', 'Живых/шаг', 'Вызовов/активного'] + timing)
    for name, info in result['kinds'].items():
        line(name if info['present'] else name + ' отсутствует', info['callbacks_step'], info['living_step'],
             info['slides_callback'], *metric(info['slide']))
    lines.extend(['', 'Активные учитывают все входы в физический шаг, включая падения. '
                  'Особей/шаг и вызовов/особь относятся к исполнителям выбранного действия.'])
    for title, field in [('Вызовы по месту', 'sites'), ('Вид, состояние и место slide', 'kind_state_site'),
                         ('Толчки и прямые записи', 'external'), ('Срезы slide', 'slices'),
                         ('Операции', 'operations')]:
        table(title, ['Срез'] + timing + ['м/с до', 'мм за ход', 'Группы', 'Контакты'])
        for name, b in result[field].items():
            if field == 'slices' and '/' in name:
                continue
            line(name, *metric(b), b['speed_m_s'], b['travel_mm'], b['groups'], b['contacts'])
    lines.extend(['', 'Доступные контакты сгруппированы по возвращённым столкновениям. '
                  'Внутренние итерации Jolt неизвестны. Срезы и операции пересекаются.'])
    for title, field in [('Стадии ходьбы', 'stages'), ('Причины', 'reasons'), ('Вид и причина', 'by_kind_reason')]:
        table(title, ['Срез', 'Ходов', 'Проб', 'Попытка', 'Зазор', 'Вертикаль', 'Установка', 'Slide', 'Попытка + slide'])
        for name, b in result[field].items():
            line(name, b['chain']['calls'], b['vertical']['calls'],
                 *[b[item]['ms_step'] for item in ('attempt', 'clear', 'vertical', 'apply', 'slide', 'chain')])
    lines.extend(['', 'Время в мс/шаг. Попытка включает проверку зазора, вертикальную пробу, установку и их счётчики. '
                  'Переход к slide случается после отказа. В no_path измерен только slide.'])
    table('Признаки до проб', ['Признак', 'Предсказано отказов', 'Ошибки', 'Потолок, мс/шаг', 'Бюджет на проверку, мкс'])
    for name, d in result['predicates'].items():
        line(name, d['predicted'], d.get('false_positive', 0), d['avoidable_query_ceiling_ms_step'], d['max_guard_us_per_check'])
    lines.extend(['', 'Потолок учитывает только верно распознанные отказы. Ошибка исключает пропуск по этому признаку. '
                  'Нулевое число ошибок на конечной выборке само по себе не доказывает корректность.'])
    table('Соседние шаги одной особи', ['Вход', 'Сравнений', 'Применено', 'Изменён ответ', 'Сменилось решение', 'Проба, мс/шаг'])
    for name, d in result['vertical_repeat'].items():
        line(name, d['n'], d.get('applied', 0), d.get('result_changed', 0), d.get('accepted_changed', 0),
             d.get('vert_us', 0)/(s['ticks'] * 1000))
    table('Частые препятствия', ['Индекс', 'Узел', 'Слой', 'Форма', 'Контакты зазора/проб', 'Ходы с контактом'])
    support, hits = Counter(), Counter()
    for key, n in result['support_obstacles'].items():
        support[int(key.split('/')[-1])] += n
    for key, b in result['by_obstacle'].items():
        hits[int(key.split('/')[-1])] += b['calls']
    for i, _ in (hits + support).most_common(20):
        obj = result['objects'][i]
        line(i, obj['node'], obj['layer'], str(obj['shape']) + ' ' + obj['type'], support[i], hits[i])
    table('Расходы наблюдателя', ['Измерение', 'Значение'])
    for name, value in s['distortion'].items():
        line(name, value)
    lines.extend(['', 'Подробности, условия отбора и формат двоичных записей приведены в tests/hq12/move/README.md.'])
    return '\n'.join(lines) + '\n'
