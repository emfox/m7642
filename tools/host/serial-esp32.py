#!/usr/bin/env python3
"""Read/write the TV HDMI2 UART bridged by the ESP32 at 192.168.10.66:2323."""
import argparse, socket, sys, time
p=argparse.ArgumentParser()
p.add_argument('-t','--seconds',type=float,default=3.0)
p.add_argument('-o','--out',default='')
p.add_argument('-c','--cmd',action='append',default=[])
p.add_argument('--host',default='192.168.10.66')
p.add_argument('--port',type=int,default=2323)
a=p.parse_args()
s=socket.create_connection((a.host,a.port),timeout=3)
s.settimeout(0.2)
f=open(a.out,'wb') if a.out else None
if a.cmd:
    s.sendall(b'\r\n')
    time.sleep(0.2)
    for c in a.cmd:
        s.sendall(c.encode()+b'\r\n')
        time.sleep(0.2)
end=time.time()+a.seconds
data=bytearray()
while time.time()<end:
    try:
        b=s.recv(4096)
        if not b: break
        data+=b
        if f: f.write(b); f.flush()
    except socket.timeout:
        pass
if f: f.close()
s.close()
sys.stdout.buffer.write(data)
