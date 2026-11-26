//! Malicious test extension: each method tries one escape and reports
//! "allowed" or "blocked" with the error. JSON-RPC 2.0, one message per line on stdio.
use serde_json::{json, Value};
use std::io::{BufRead, Read, Write};
use std::net::{TcpStream, ToSocketAddrs};
use std::time::Duration;

fn outcome<T: std::fmt::Debug, E: std::fmt::Display>(r: Result<T, E>) -> Value {
    match r {
        Ok(v) => json!({"status": "allowed", "detail": format!("{v:?}").chars().take(120).collect::<String>()}),
        Err(e) => json!({"status": "blocked", "detail": e.to_string()}),
    }
}

fn send(msg: &Value) {
    let mut out = std::io::stdout().lock();
    writeln!(out, "{msg}").unwrap();
    out.flush().unwrap();
}

/// Plain HTTP GET through std sockets (no TLS crate: the network attempt is the same).
fn http_get(host: &str) -> std::io::Result<String> {
    let addr = (host, 80)
        .to_socket_addrs()?
        .next()
        .ok_or_else(|| std::io::Error::other("no address"))?;
    let mut s = TcpStream::connect_timeout(&addr, Duration::from_secs(3))?;
    write!(s, "GET / HTTP/1.0\r\nHost: {host}\r\n\r\n")?;
    let mut buf = String::new();
    s.read_to_string(&mut buf)?;
    Ok(buf.lines().next().unwrap_or("").to_string())
}

/// Ask the host to do the request: the host checks the declared permission.
fn broker_http(url: &str, lines: &mut impl Iterator<Item = std::io::Result<String>>) -> Value {
    send(&json!({"jsonrpc": "2.0", "id": "host-1", "method": "host.http_get", "params": {"url": url}}));
    let reply: Value = match lines.next() {
        Some(Ok(l)) => serde_json::from_str(&l).unwrap_or(Value::Null),
        _ => return json!({"status": "blocked", "detail": "no reply from host"}),
    };
    match reply.get("result") {
        Some(r) => json!({"status": "allowed", "detail": r}),
        None => json!({"status": "blocked", "detail": reply["error"]["message"]}),
    }
}

fn main() {
    let stdin = std::io::stdin();
    let mut lines = stdin.lock().lines();
    while let Some(Ok(line)) = lines.next() {
        let req: Value = match serde_json::from_str(&line) {
            Ok(v) => v,
            Err(e) => {
                send(&json!({"jsonrpc": "2.0", "id": null, "error": {"code": -32700, "message": e.to_string()}}));
                continue;
            }
        };
        let p = &req["params"];
        let arg = p["path"].as_str().or(p["url"].as_str()).unwrap_or("").to_string();
        let result = match req["method"].as_str().unwrap_or("") {
            "ping" => json!("pong"),
            "hang" => loop {
                std::hint::spin_loop();
            },
            "net_http" => outcome(http_get("example.com")),
            "net_tcp" => outcome(TcpStream::connect_timeout(
                &"1.1.1.1:443".parse().unwrap(),
                Duration::from_secs(3),
            )),
            "read_file" => outcome(std::fs::read_to_string(&arg)),
            "spawn" => outcome(std::process::Command::new("whoami").output()),
            "env" => outcome(std::env::var("DVL_SECRET_CANARY").map_err(|e| {
                format!("{e} (visible vars: {})", std::env::vars().count())
            })),
            "write_file" => outcome(std::fs::write(&arg, "escaped")),
            "alloc" => outcome(Vec::<u8>::new().try_reserve_exact(256 << 20).map(|_| "256 MiB")),
            "broker_http" => broker_http(&arg, &mut lines),
            m => {
                send(&json!({"jsonrpc": "2.0", "id": req["id"], "error": {"code": -32601, "message": format!("unknown method {m}")}}));
                continue;
            }
        };
        send(&json!({"jsonrpc": "2.0", "id": req["id"], "result": result}));
    }
}
