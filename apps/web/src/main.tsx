import './styles/tailwind.css';
import './styles/base.css';

async function start() {
  await import('./render-app');
}

void start().catch(() => {
  const root = document.getElementById('root')!;
  root.replaceChildren();
  const main = document.createElement('main');
  main.className = 'login-page da-atmosphere-quiet grid min-h-dvh place-items-center px-5 py-12 font-da-ui text-da-ink';
  const panel = document.createElement('section');
  panel.className = 'login-panel da-glass-panel w-full max-w-sm rounded-da-hero-panel p-8 max-sm:p-6';
  const title = document.createElement('h1');
  title.className = 'm-0 text-[28px] font-bold tracking-tight text-da-ink';
  title.textContent = '暂时无法打开 DontsApp';
  const message = document.createElement('p');
  message.setAttribute('role', 'alert');
  message.className = 'my-5 text-sm leading-7 text-da-ink-2';
  message.textContent = '页面加载失败，请检查网络连接后重试。';
  const retry = document.createElement('button');
  retry.className =
    'primary-button box-border min-h-11 cursor-pointer rounded-da-control border-0 bg-da-action px-5 py-2.5 text-sm font-semibold text-da-on-action shadow-da-segment hover:bg-da-action-hover';
  retry.type = 'button';
  retry.textContent = '重新打开';
  retry.onclick = () => window.location.reload();
  panel.append(title, message, retry);
  main.append(panel);
  root.append(main);
});
