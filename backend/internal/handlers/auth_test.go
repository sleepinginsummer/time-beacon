package handlers

import (
	"context"
	"database/sql"
	"database/sql/driver"
	"encoding/json"
	"errors"
	"io"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/golang-jwt/jwt/v5"
	"golang.org/x/crypto/bcrypt"
	"subscription-management/backend/internal/config"
)

// 使用标准库驱动接口模拟查询结果，覆盖数据库异常被误报为 401 的回归。
type loginConnector struct {
	err  error
	rows [][]driver.Value
}

func (c loginConnector) Connect(context.Context) (driver.Conn, error) { return loginConn{c}, nil }
func (c loginConnector) Driver() driver.Driver                        { return loginDriver{} }

type loginDriver struct{}

func (loginDriver) Open(string) (driver.Conn, error) { return nil, errors.New("不使用 DSN") }

type loginConn struct{ loginConnector }

func (loginConn) Prepare(string) (driver.Stmt, error) { return nil, errors.New("不使用预编译") }
func (loginConn) Close() error                        { return nil }
func (loginConn) Begin() (driver.Tx, error)           { return nil, errors.New("不使用事务") }
func (c loginConn) QueryContext(_ context.Context, query string, args []driver.NamedValue) (driver.Rows, error) {
	if query != "select id,username,password_hash,role from users where username=? and deleted=0" || len(args) != 1 || args[0].Value != "user@example.com" {
		return nil, errors.New("登录查询参数不正确")
	}
	return &loginRows{rows: c.rows}, c.err
}

type loginRows struct{ rows [][]driver.Value }

func (*loginRows) Columns() []string { return []string{"id", "username", "password_hash", "role"} }
func (*loginRows) Close() error      { return nil }
func (r *loginRows) Next(dest []driver.Value) error {
	if len(r.rows) == 0 {
		return io.EOF
	}
	copy(dest, r.rows[0])
	r.rows = r.rows[1:]
	return nil
}

func TestLogin(t *testing.T) {
	hash, err := bcrypt.GenerateFromPassword([]byte("correct-password"), bcrypt.MinCost)
	if err != nil {
		t.Fatal(err)
	}
	user := [][]driver.Value{{int64(1), "user@example.com", string(hash), "admin"}}
	const validBody = `{"username":"user@example.com","password":"correct-password"}`
	cases := []struct {
		name    string
		body    string
		conn    loginConnector
		status  int
		message string
	}{
		{"数据库故障", validBody, loginConnector{err: errors.New("Error 3159: require_secure_transport=ON")}, 500, "登录服务暂不可用，请稍后重试"},
		{"账号不存在", validBody, loginConnector{}, 401, "用户名或密码错误"},
		{"密码错误", `{"username":"user@example.com","password":"wrong-password"}`, loginConnector{rows: user}, 401, "用户名或密码错误"},
		{"请求无效", `{`, loginConnector{}, 400, "用户名和密码必填"},
		{"缺少密码", `{"username":"user@example.com"}`, loginConnector{}, 400, "用户名和密码必填"},
		{"登录成功", validBody, loginConnector{rows: user}, 200, "ok"},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			db := sql.OpenDB(tc.conn)
			defer db.Close()
			app := App{DB: db, Config: config.Config{JWTSecret: "test-signing-key"}}
			w := httptest.NewRecorder()
			app.Login(w, httptest.NewRequest("POST", "/api/auth/login", strings.NewReader(tc.body)))
			if w.Code != tc.status {
				t.Fatalf("status=%d, want %d; body=%s", w.Code, tc.status, w.Body.String())
			}
			var result struct {
				Code    int    `json:"code"`
				Message string `json:"message"`
				Data    struct {
					Token string `json:"token"`
				} `json:"data"`
			}
			if err := json.Unmarshal(w.Body.Bytes(), &result); err != nil {
				t.Fatal(err)
			}
			if result.Message != tc.message {
				t.Fatalf("message=%q, want %q", result.Message, tc.message)
			}
			if tc.status != 200 {
				if result.Code != tc.status || result.Data.Token != "" {
					t.Fatalf("错误响应异常: %+v", result)
				}
				return
			}
			token, err := jwt.Parse(result.Data.Token, func(*jwt.Token) (any, error) {
				return []byte(app.Config.JWTSecret), nil
			}, jwt.WithValidMethods([]string{"HS256"}))
			if err != nil || !token.Valid {
				t.Fatalf("登录令牌无效: %v", err)
			}
			claims := token.Claims.(jwt.MapClaims)
			if claims["uid"] != float64(1) || claims["role"] != "admin" {
				t.Fatalf("登录令牌身份异常: %+v", claims)
			}
		})
	}
}
