const button = document.querySelector('#staging-password-reset');
const message = document.querySelector('#staging-password-status');

button.addEventListener('click', async () => {
  const email = document.querySelector('#email');
  if (!email.reportValidity() || !email.value.trim()) return;
  if (!email.value.trim().includes('@') || email.value.trim().toLowerCase().endsWith('@accounts.vlxd-staging.invalid')) {
    message.textContent = 'Nhập email nhận thư đã được cấp quyền để đặt lại mật khẩu.';
    return;
  }
  button.disabled = true;
  try {
    const response = await fetch('/api/config', { cache: 'no-store' });
    if (!response.ok) throw new Error();
    const config = await response.json();
    const reset = await fetch(`https://identitytoolkit.googleapis.com/v1/accounts:sendOobCode?key=${encodeURIComponent(config.apiKey)}`, {
      method: 'POST', headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ requestType: 'PASSWORD_RESET', email: email.value.trim() }),
      redirect: 'error',
    });
    if (reset.status >= 429) throw new Error();
    message.textContent = 'Nếu email đã được cấp quyền thử, hãy kiểm tra hộp thư để đặt mật khẩu staging.';
  } catch {
    message.textContent = 'Chưa gửi được yêu cầu. Bạn có thể thử lại sau.';
  } finally {
    button.disabled = false;
  }
});
