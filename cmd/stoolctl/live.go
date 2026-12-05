package main

import (
	"bytes"
	_ "embed"
	"encoding/hex"
	"fmt"
	"html/template"
	"net"
	"net/http"
	"net/url"
	"strings"
	"time"
)

//go:embed clock.html
var clockHTML string

func live(args []string) error {
	fs, r := newReadFlags("live")
	round := fs.Int64("round", 0, "round number")
	if err := parseFlags(fs, args); err != nil {
		return err
	}
	if r.id < 1 || *round < 1 {
		return fmt.Errorf("live needs a positive -id and -round")
	}
	remote := r.remote
	if !strings.Contains(remote, "://") {
		remote = "http://" + remote
	}
	rpc, err := url.Parse(remote)
	if err != nil {
		return err
	}
	if rpc.Scheme == "tcp" {
		rpc.Scheme = "http"
	}
	if rpc.Host == "" || (rpc.Scheme != "http" && rpc.Scheme != "https") {
		return fmt.Errorf("invalid RPC URL %q", r.remote)
	}
	query := fmt.Sprintf("%s:clock/%d/%d", r.realm, r.id, *round)
	rpc = rpc.JoinPath("abci_query")
	params := rpc.Query()
	params.Set("path", `"vm/qrender"`)
	params.Set("data", "0x"+hex.EncodeToString([]byte(query)))
	rpc.RawQuery = params.Encode()
	var page bytes.Buffer
	view := struct {
		Table int
		Round int64
		RPC   string
	}{r.id, *round, rpc.String()}
	if err := template.Must(template.New("clock").Parse(clockHTML)).Execute(&page, view); err != nil {
		return err
	}
	listener, err := net.Listen("tcp4", "127.0.0.1:0")
	if err != nil {
		return err
	}
	fmt.Printf("Live round clock: http://%s/\n", listener.Addr())
	server := &http.Server{ReadHeaderTimeout: 5 * time.Second, Handler: http.HandlerFunc(func(w http.ResponseWriter, req *http.Request) {
		if req.URL.Path != "/" {
			http.NotFound(w, req)
			return
		}
		w.Header().Set("Content-Type", "text/html; charset=utf-8")
		http.ServeContent(w, req, "clock.html", time.Time{}, bytes.NewReader(page.Bytes()))
	})}
	return server.Serve(listener)
}
