import json, random, sys
from xml.sax.saxutils import escape
random.seed(3)
u = lambda: '%08x-%04x-4%03x-a%03x-%012x' % (random.getrandbits(32), random.getrandbits(16), random.getrandbits(12), random.getrandbits(12), random.getrandbits(48))
cards = {f'tcg:mtg:{u()}': random.randint(1, 5) for _ in range(9000)}
data = {'wishlist': [u() for _ in range(400)], 'owned': [u() for _ in range(900)], 'cardBook': {'cards': cards, 'got': {k: '2026-05-05T10:00:00Z' for k in cards}}, 'minigames': {'account': True, 'coins': 777123}}
big = json.dumps(data)
rows = {'valowish_app_data_v1': big, 'valowish_app_sync_v1_x': big}
for i in range(4):
    rows[f'stats.lines2.p{i}'] = json.dumps([{'id': u(), 'k': random.randint(0, 40), 'm': 'x' * 300} for _ in range(3000)])
print("<?xml version='1.0' encoding='utf-8' standalone='yes' ?>\n<map>")
for k, v in rows.items():
    print(f'    <string name="flutter.{k}">{escape(v, {chr(34): "&quot;"})}</string>')
print('</map>')
