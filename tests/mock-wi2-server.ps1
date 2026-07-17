param([int]$Port = 18378, [int]$MaxRequests = 60)
$ErrorActionPreference = 'Stop'
$listener = [System.Net.HttpListener]::new()
$listener.Prefixes.Add("http://localhost:$Port/")
$listener.Start()
Write-Host "mock wi2 gateway listening on $Port"
$count = 0
while ($count -lt $MaxRequests) {
    $ctx = $listener.GetContext()
    $count++
    $req = $ctx.Request
    $res = $ctx.Response
    $path = $req.Url.AbsolutePath
    $body = ''
    switch ($path) {
        '/redirect302wi2' {
            $res.StatusCode = 302
            $res.AddHeader('Location', 'https://service.wi2.ne.jp/wi2auth/redirect?ap_id=9999&essid=.Wi2_Free_at_%5BSK.GROUP%5D')
        }
        '/redirect302msn' {
            $res.StatusCode = 302
            $res.AddHeader('Location', 'http://go.microsoft.com/fwlink/?LinkID=219472&clcid=0x409')
        }
        '/plain200' { $res.StatusCode = 200; $body = 'hello world' }
        '/meta200' {
            $res.StatusCode = 200
            $res.ContentType = 'text/html'
            $body = '<html><head><meta http-equiv="refresh" content="0;url=https://service.wi2.ne.jp/wi2auth/redirect?ap_id=9999"></head><body>portal</body></html>'
        }
        '/wi2auth/redirect' {
            $res.StatusCode = 200
            $res.AddHeader('Set-Cookie', 'wi2sid=testcookie123; Path=/')
            $body = '<html>portal top</html>'
        }
        '/wi2auth/xhr/login' {
            $reader = [System.IO.StreamReader]::new($req.InputStream)
            $reqBody = $reader.ReadToEnd()
            $cookie = [string]$req.Headers['Cookie']
            if ($cookie -match 'wi2sid=testcookie123' -and $reqBody -match '"login_method"\s*:\s*"onetap"') {
                $body = '{"result":true,"message":"AUTHENTICATED"}'
            } else {
                $body = ('{{"result":false,"message":"BAD","cookie":"{0}"}}' -f $cookie)
            }
            $res.StatusCode = 200
            $res.ContentType = 'application/json'
        }
        '/quit' { $res.StatusCode = 200; $body = 'bye' }
        default { $res.StatusCode = 404; $body = 'nf' }
    }
    $bytes = [System.Text.Encoding]::UTF8.GetBytes($body)
    $res.ContentLength64 = $bytes.Length
    $res.OutputStream.Write($bytes, 0, $bytes.Length)
    $res.Close()
    if ($path -eq '/quit') { break }
}
$listener.Stop()
Write-Host "mock server done after $count requests"
