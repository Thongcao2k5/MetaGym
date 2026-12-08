import { readFileSync } from 'node:fs';

const brandMark = readFileSync(new URL('./assets/brand_mark.svg', import.meta.url), 'utf8');
export const escapeHtml = (value) => String(value).replace(/[&"<>']/g, c =>
  ({ '&': '&amp;', '"': '&quot;', '<': '&lt;', '>': '&gt;', "'": '&#39;' })[c]);

const arrow = '<svg viewBox="0 0 24 24" aria-hidden="true"><path d="M5 12h14m-6-6 6 6-6 6"/></svg>';
const shield = '<svg viewBox="0 0 24 24" aria-hidden="true"><path d="m12 3 7 3v6c0 4-7 9-7 9s-7-5-7-9V6l7-3Z"/><path d="m9 12 2 2 4-4"/></svg>';
const icons = {
  checkout: '<path d="M5 7h14v13H5zM8 7V5a4 4 0 0 1 8 0v2M9 12h6m-3-3v6"/>',
  return: '<rect x="6" y="2" width="12" height="20" rx="3"/><path d="M10 18h4m-2-12v8m-3-3 3 3 3-3"/>',
};

const css = `
:root{color-scheme:dark;--canvas:#0f1115;--surface:#181b22;--text:#f7f9fc;--muted:#b8b0a8;--accent:#ff5e36;--line:#45413c}
*{box-sizing:border-box}html{min-height:100%;background:var(--canvas)}body{margin:0;color:var(--text);font:400 14px/1.6 "Be Vietnam Pro",system-ui,-apple-system,"Segoe UI",sans-serif;background:radial-gradient(ellipse at 8% 8%,#49302560,transparent 50%),radial-gradient(ellipse at 100% 75%,#26344750,transparent 55%),var(--canvas);min-height:100svh}
body:before{content:"";position:fixed;inset:0;pointer-events:none;background:linear-gradient(120deg,transparent 25%,#fff1 25.1%,transparent 25.3%,transparent 75%,#fff1 75.1%,transparent 75.3%);opacity:.18}
.shell{position:relative;width:min(100%,480px);margin:auto;padding:32px 20px max(32px,env(safe-area-inset-bottom))}.brand{display:flex;align-items:center;gap:10px;margin-bottom:32px}.brand-mark{width:44px;height:44px;display:grid;place-items:center;background:#ff5e3610;border:1px solid #ff5e3638;border-radius:14px}.brand-mark svg{width:38px;height:38px}.wordmark{font-size:20px;font-weight:800;letter-spacing:-.7px;line-height:1.2}.brand-caption{font-size:11px;letter-spacing:2px;color:var(--muted);margin-top:3px}.environment{margin-left:auto;border:1px solid #81766a66;border-radius:30px;padding:5px 10px;color:#d0c7bc;font-size:11px;letter-spacing:1px;font-weight:700}
.card{background:linear-gradient(145deg,#342d28ed,#211f20f5 70%);border:1px solid #a79d9270;border-radius:24px;padding:28px 24px;box-shadow:inset 0 1px #fff5e91f,0 24px 60px #0004;overflow:hidden}.hero-icon{width:64px;height:64px;display:grid;place-items:center;background:linear-gradient(135deg,#ff5e3626,#ff5e3608);border:1px solid #ff8e6e66;border-radius:20px;color:#ff9578;margin-bottom:24px}.hero-icon svg{width:30px;height:30px;fill:none;stroke:currentColor;stroke-width:1.7;stroke-linecap:round;stroke-linejoin:round}.eyebrow{font-size:11px;font-weight:700;letter-spacing:1.7px;color:#c9b8a6;margin:0 0 8px}h1{font-size:28px;font-weight:750;line-height:1.25;letter-spacing:-.8px;margin:0 0 14px;max-width:340px}.description{color:var(--muted);margin:0 0 24px;font-size:14px;line-height:1.7}.details{padding:20px 0;border-block:1px solid #a79d9233;margin:0 0 24px}.detail-row{display:flex;justify-content:space-between;gap:16px;align-items:baseline}.detail-row+.detail-row{margin-top:14px}.detail-row dt{color:var(--muted);flex-shrink:0;font-size:12px}.detail-row dd{margin:0;text-align:right;font-weight:600;overflow-wrap:anywhere}.detail-row .amount{font-size:24px;font-weight:750;letter-spacing:-.6px;font-variant-numeric:tabular-nums;color:#ffab8f}.status{display:flex;align-items:center;gap:8px;color:#c9ddf2;font-size:12px;font-weight:600;margin:0 0 16px}.dot{width:7px;height:7px;border-radius:50%;background:#a9c7e8;box-shadow:0 0 0 4px #a9c7e812;flex-shrink:0}.actions{margin:0}.button{display:flex;align-items:center;justify-content:center;gap:12px;width:100%;min-height:52px;border:1px solid #ff966a66;border-radius:14px;background:linear-gradient(135deg,#ff6e43,#e94c29);box-shadow:inset 0 1px #ffffff24,0 6px 18px #ff5e361c;color:white;text-decoration:none;font:700 15px/1.5 inherit;font-family:inherit;font-size:15px;font-weight:700;padding:14px 16px;cursor:pointer;transition:transform .16s,filter .16s}.button svg{width:20px;height:20px;fill:none;stroke:currentColor;stroke-width:1.8;stroke-linecap:round;stroke-linejoin:round}.button:hover{filter:brightness(1.07)}.button:active{transform:scale(.98)}.button:focus-visible{outline:3px solid #a9c7e8;outline-offset:4px}.hint{font-size:12px;line-height:1.6;color:var(--muted);text-align:center;margin:14px 0 0}.steps{list-style:none;margin:24px 0 0;padding:0;display:flex;align-items:center;justify-content:center;gap:8px;font-size:11px;color:#a8a3a0}.steps .active{color:#f4d8c8;font-weight:700}.steps .divider{width:16px;height:1px;background:#7e736755}.footnote{display:flex;justify-content:center;align-items:center;gap:7px;color:#aaa9ad;font-size:11px;margin:24px 0 0}.footnote svg{width:15px;height:15px;fill:none;stroke:currentColor;stroke-width:1.7;stroke-linecap:round;stroke-linejoin:round}.footer{margin-top:28px;text-align:center;color:#a3a1a5;font-size:11px;letter-spacing:.5px}.footer span{color:#edb498}
@media(min-width:700px){.shell{padding-top:64px}.brand{margin-bottom:40px}.card{padding:32px}h1{font-size:30px}}
@media(max-width:359px){.shell{padding-inline:16px}.card{padding:24px 20px}h1{font-size:24px}.steps{gap:6px}}
@media(prefers-reduced-motion:reduce){*{transition:none!important}}
`;

export function renderPaymentPage({ kind, nonce, payment, action, fields = {} }) {
  const checkout = kind === 'checkout';
  const title = checkout ? 'Sẵn sàng cho<br>hành trình mới' : 'Trở về MetaGym';
  const description = checkout
    ? 'Bạn sẽ được chuyển đến SePay để hoàn tất thanh toán gói tập đã chọn.'
    : 'Tiếp tục hành trình tập luyện của bạn. Mở ứng dụng để xem kết quả thanh toán và gói tập.';
  const inputs = Object.entries(fields).map(([name, value]) =>
    `<input type="hidden" name="${escapeHtml(name)}" value="${escapeHtml(value)}">`).join('');
  const button = checkout
    ? `<form class="actions" id="checkout" method="POST" action="${escapeHtml(action)}">${inputs}<button class="button" type="submit">Tiếp tục thanh toán ${arrow}</button></form>`
    : `<a class="button" href="metagym://payment-return/member/features/membership">Mở ứng dụng MetaGym ${arrow}</a>`;
  return `<!doctype html><html lang="vi"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1,viewport-fit=cover"><meta name="theme-color" content="#0f1115"><title>${checkout ? 'Thanh toán gói tập' : 'Quay lại'} · MetaGym</title><style nonce="${nonce}">${css}</style></head><body>
  <main class="shell"><header class="brand"><div class="brand-mark" aria-hidden="true">${brandMark}</div><div><div class="wordmark">MetaGym</div><div class="brand-caption">MOVE. GROW. REPEAT.</div></div><span class="environment">SANDBOX</span></header>
  <section class="card" aria-labelledby="page-title"><div class="hero-icon" aria-hidden="true"><svg viewBox="0 0 24 24">${icons[kind]}</svg></div><p class="eyebrow">HỘI VIÊN METAGYM</p><h1 id="page-title">${title}</h1><p class="description">${description}</p>
  ${checkout ? `<dl class="details"><div class="detail-row"><dt>Gói tập</dt><dd>${escapeHtml(payment.plan_name_snapshot || 'Gói hội viên MetaGym')}</dd></div><div class="detail-row"><dt>Tổng thanh toán</dt><dd class="amount">${escapeHtml(new Intl.NumberFormat('vi-VN', { style: 'currency', currency: 'VND', maximumFractionDigits: 0 }).format(payment.amount))}</dd></div><div class="detail-row"><dt>Phương thức</dt><dd>Chuyển khoản · SePay</dd></div></dl>` : `<p class="status"><span class="dot"></span>Kết quả được xác nhận trong ứng dụng</p>`}
  ${button}<p class="hint">${checkout ? 'Đang mở cổng thanh toán…<br>Nếu chưa chuyển trang, chạm nút ở trên.' : 'Nếu ứng dụng chưa mở, hãy quay lại MetaGym<br>và chọn Gói tập → Kiểm tra trạng thái.'}</p></section>
  <ol class="steps" aria-label="Các bước thanh toán"><li>Chọn gói</li><li class="divider" aria-hidden="true"></li><li class="${checkout ? 'active' : ''}">Thanh toán</li><li class="divider" aria-hidden="true"></li><li class="${checkout ? '' : 'active'}">Về ứng dụng</li></ol><p class="footnote">${shield}Môi trường thử nghiệm · Không chuyển tiền thật</p><footer class="footer">TẬP LUYỆN HÔM NAY. <span>BỨT PHÁ NGÀY MAI.</span></footer></main>
  ${checkout ? `<script nonce="${nonce}">document.getElementById('checkout').submit()</script>` : ''}</body></html>`;
}
