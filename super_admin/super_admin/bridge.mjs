import { spawn } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import { resolve as resolvePath,join } from 'node:path';
import { ApiError } from './core.mjs';

export function domainCommand(data, commands, actor, operationId) {
  return new Promise((resolve, reject) => {
    const binary = process.env.SUPER_ADMIN_DART ?? (process.platform === 'win32' ? 'D:/development/flutter/bin/cache/dart-sdk/bin/dart.exe' : 'dart');
    const root = process.env.SUPER_ADMIN_PROJECT_ROOT ? resolvePath(process.env.SUPER_ADMIN_PROJECT_ROOT) : fileURLToPath(new URL('../../', import.meta.url));
    const entry = fileURLToPath(new URL('./domain_bridge.dart',import.meta.url));
    const env = Object.fromEntries(['Path', 'PATH', 'SystemRoot', 'TEMP', 'TMP', 'HOME', 'USERPROFILE'].filter(key => process.env[key]).map(key => [key, process.env[key]]));
    const child = spawn(binary, ['--packages='+join(root,'.dart_tool','package_config.json'), entry], { cwd: root, env, windowsHide: true, stdio: ['pipe', 'pipe', 'pipe'] });
    let output = '', size = 0, finished = false;
    const fail = error => { if (!finished) { finished = true; clearTimeout(timer); child.kill(); reject(error); } };
    const timer = setTimeout(() => fail(new ApiError(504, 'DOMAIN_TIMEOUT', 'Domain xử lý quá lâu; chưa ghi dữ liệu.')), 30000);
    child.on('error', () => fail(new ApiError(503, 'DART_UNAVAILABLE', 'Chưa chạy được Dart SDK. Kiểm tra SUPER_ADMIN_DART và package_config, không tự tải SDK.')));
    child.stdout.setEncoding('utf8');
    child.stdout.on('data', chunk => { size += chunk.length; if (size > 16 * 1024 * 1024) fail(new ApiError(413, 'DOMAIN_TOO_LARGE', 'Kết quả domain quá lớn.')); else output += chunk; });
    child.stderr.on('data', () => {}); // Never forward compiler paths or environment to browser.
    child.on('close', () => {
      if (finished) return;
      finished = true; clearTimeout(timer);
      try { const result = JSON.parse(output); if (!result.ok) reject(new ApiError(422, 'DOMAIN_REJECTED', result.message)); else resolve(result); }
      catch { reject(new ApiError(503, 'DOMAIN_FAILED', 'Domain chưa khởi chạy được. Kiểm tra source/SDK bằng lệnh analyze.')); }
    });
    child.stdin.on('error', () => {});
    child.stdin.end(JSON.stringify({ data, commands, actor, operationId }));
  });
}
