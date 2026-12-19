"""Local, self-contained summary of verified natural runs."""
from html import escape


def duration(seconds):
    if seconds is None:
        return "—"
    minutes, tenths = divmod(round(seconds*10), 600)
    return f"{minutes}:{tenths/10:04.1f}"


def render(records, totals, fps):
    parts = ["""<!doctype html><html lang="zh-CN"><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>自然局对照 · Isaac Speedrun AI</title>
<style>
*{box-sizing:border-box}body{margin:0;background:#f4f5ef;color:#213731;font:15px/1.6 system-ui,"Microsoft YaHei",sans-serif;font-variant-numeric:tabular-nums}
main{max-width:1060px;margin:32px auto;padding:0 22px 36px}h1{margin:0;font-size:32px}h2{font-size:20px;margin:28px 0 10px}
p,small,th{color:#51665f;font-size:14px}p{margin:6px 0 14px}header{background:#123e35;color:white;border-radius:15px;padding:22px 26px}
header small{color:#a6e6cf;font-weight:600;letter-spacing:.12em}header p{color:#d5eee4;margin:4px 0}
.scroll{overflow:auto}table{border-collapse:collapse;background:white;width:100%;white-space:nowrap}td,th{padding:10px 14px;text-align:right;border-bottom:1px solid #e1e6df}
td:first-child,th:first-child{text-align:left}th{background:#e9eee8;font-weight:500}tr:last-child td{border:0}
details,.scroll{border:1px solid #dce3db;border-radius:12px;background:white;margin:6px 0}
summary{cursor:pointer;padding:12px 16px}summary:hover,details[open] summary{background:#e9f4ee;border-radius:11px}
.line{display:inline-grid;grid-template-columns:1.5fr 1.2fr 1fr 1.2fr 1.2fr 1fr;width:96%;gap:8px;align-items:center}
.line span{text-align:right}.line b{letter-spacing:.04em}strong{color:#007356}.dead{color:#ac4022}.idle{color:#8a5b09}
.body{padding:6px 17px 14px}.bar{background:#e1e9e5;height:10px;border-radius:5px;overflow:hidden}.bar i{display:block;height:100%;background:#19876c}
.axis{display:grid;grid-template-columns:58px 1fr 100px 100px 74px;gap:10px;align-items:center;text-align:right;font-size:14px;padding:4px 1px}
.axis span:first-child{text-align:left}.axis.head{font-size:12px;color:#64766d}
@media(max-width:740px){main{padding:0 10px;margin:15px auto}h1{font-size:24px}.line{grid-template-columns:repeat(3,1fr);width:93%;font-size:13px}.line span{text-align:left}.axis{grid-template-columns:42px 1fr 58px 58px 44px;font-size:12px;gap:6px}.body{padding:6px 10px}summary{padding:10px}}
</style><main><header><small>ISAAC SPEEDRUN AI　/　自然局实测</small>
<h1>通关率与耗时</h1>"""]
    add=parts.append
    add(f'<p>共 {len(records)} 次尝试　·　{records[0]["rate"]} 倍档　·　时间为分:秒</p></header>')
    add('<h2>版本对照</h2><div class="scroll"><table><tr><th>版本</th><th>通关 / 尝试</th><th>通关率</th>'
        '<th>阵亡</th><th>超时</th><th>胜局均时</th><th>胜局中位数</th><th>胜局平均实耗</th></tr>')
    for version,t in totals.items():
        add(f'<tr><td><b>{escape(version)}</b></td><td>{t["wins"]} / {t["attempts"]}</td>'
            f'<td><strong>{t["win_rate"]:.1%}</strong></td><td>{t["deaths"]}</td><td>{t["timeouts"]}</td>'
            f'<td>{duration(t["win_seconds"])}</td><td>{duration(t["median_win_seconds"])}</td>'
            f'<td>{duration(t["win_wall_seconds"])}</td></tr>')
    add('</table></div><p>阵亡与确认超时计入尝试总数。均时和中位数只统计通关局。实耗从新局开始计到结局或停止，'
        '不含启动游戏的时间。不同种子的路线和配装会影响成绩，小样本只作观察。</p>')
    outcomes={"Win":("通关","win"),"Game over":("阵亡","dead"),"timeout":("超时","idle")}
    maximum=max(1,max(s["active"] for r in records for s in r["stages"]))
    for version in totals:
        add(f'<h2>AI {escape(version)}</h2><p>展开种子查看分层时间与掉血来源。所有进度条使用同一时长刻度。</p>')
        for r in records:
            if r["version"]!=version:
                continue
            status,css=outcomes[r["result"]]
            add(f'<details><summary><span class="line"><b>{escape(r["seed"])}</b><strong class="{css}">{status}</strong>'
                f'<span>第 {r["floor"]} 层</span><span>游戏 {duration(r["seconds"])}</span>'
                f'<span>实耗 {duration(r["wall_seconds"])}</span><span>受伤 {r["hits"]} 次</span></span></summary>')
            add(f'<div class="body"><p>实际 {r["actual"]:.2f} 倍　·　靠近障碍等原因暂停额外更新 {r["grid_stops"]} 次　·　'
                f'最后房型 {escape(r["last_room"])}　·　'
                f'未掉血战斗房段 {r["no_loss_visits"]}/{r["combat_visits"]}　·　'
                f'目标或最近危险记录中出现 55.2 的房段 {r["leech_visits"]}</p>')
            add('<div class="axis head"><span>楼层</span><span></span><span>接管时间</span><span>其中战斗</span><span>进房数</span></div>')
            for s in r["stages"]:
                width=100*s["active"]/maximum
                add(f'<div class="axis"><span>第 {s["floor"]} 层</span><div class="bar"><i style="width:{width:.2f}%"></i></div>'
                    f'<span>{duration(s["active"]/fps)}</span><span>{duration(s["combat"]/fps)}</span>'
                    f'<span>{s["visits"]}</span></div>')
            sources="、".join(f"{escape(k)} × {n}" for k,n in r["sources"].items()) or "无"
            if r["battles"]:
                longest="　·　".join(f'第 {b["floor"]} 层 {escape(b["layout"])}（{duration(b["seconds"])}）'
                                    for b in r["battles"])
                add(f'<p>最长战斗房段　{longest}</p>')
            add(f'<p>受伤来源　{sources}　·　支付 {r["payments"]} 次　·　来源不明的生命变化 {r["unknown"]} 次</p></div></details>')
    add('<p>游戏时间取自结局计时器，超时局留空。楼层条形图仅累计 AI 接管时的逻辑帧，过场和无法输入时的时间会有差异。'
        '55.2 是本次关注的高速冲刺怪，96.0 是绕行蝇。采样可能漏掉未被选为目标或最近危险的实体。</p></main></html>')
    return "\n".join(parts)
