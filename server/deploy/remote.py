"""Local deployment helper. Uses the encrypted key and verified known_hosts."""
import pathlib
import sys
sys.stdout.reconfigure(encoding='utf-8', errors='replace')
sys.stderr.reconfigure(encoding='utf-8', errors='replace')

root = pathlib.Path(__file__).resolve().parents[1]
sys.path.insert(0, str(root / '.deploy-deps'))
import paramiko

ssh = paramiko.SSHClient()
ssh.load_host_keys(str(pathlib.Path.home() / '.ssh' / 'known_hosts'))
ssh.set_missing_host_key_policy(paramiko.RejectPolicy())
# The initial Windows key-generation command interpreted the empty argument as
# two literal quotes. Keep the existing key encrypted, never rewrite its bytes.
key = paramiko.RSAKey.from_private_key_file(
    str(pathlib.Path.home() / '.ssh' / 'teacher_time_server_rsa'), password=chr(34) * 2)
ssh.connect('47.95.156.46', username='root', pkey=key, look_for_keys=False,
            allow_agent=False, timeout=15)
try:
    if sys.argv[1] == 'tunnel':
        import select
        import socketserver
        transport = ssh.get_transport()
        transport.set_keepalive(30)
        class Handler(socketserver.BaseRequestHandler):
            def handle(self):
                channel = transport.open_channel('direct-tcpip', ('127.0.0.1', 8080), self.client_address)
                try:
                    while True:
                        ready, _, _ = select.select([self.request, channel], [], [], 60)
                        for source in ready:
                            chunk = source.recv(65536)
                            if not chunk:
                                return
                            (channel if source is self.request else self.request).sendall(chunk)
                finally:
                    channel.close()
        class Forwarder(socketserver.ThreadingTCPServer):
            allow_reuse_address = True
            daemon_threads = True
        with Forwarder(('127.0.0.1', 18080), Handler) as forward:
            print('Encrypted tunnel ready: http://127.0.0.1:18080', flush=True)
            forward.serve_forever()
    elif sys.argv[1] == 'download':
        with ssh.open_sftp() as sftp:
            sftp.get(sys.argv[2], sys.argv[3])
        print('Download complete')
    elif sys.argv[1] == 'upload':
        with ssh.open_sftp() as sftp:
            sftp.put(sys.argv[2], sys.argv[3])
        print('Upload complete')
    else:
        command = pathlib.Path(sys.argv[2]).read_text(encoding='utf-8')
        _, out, err = ssh.exec_command(command, timeout=300)
        for line in out:
            print(line, end='', flush=True)
        errors = err.read().decode('utf-8', errors='replace')
        if errors:
            print(errors, file=sys.stderr)
        sys.exit(out.channel.recv_exit_status())
finally:
    ssh.close()
