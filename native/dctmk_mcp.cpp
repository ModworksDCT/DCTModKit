// dctmk_mcp.exe: an MCP server (Model Context Protocol, JSON-RPC over stdin/stdout) for AI assistants such as
// Claude. It lets them look into a running DataCenter Tycoon with the DCT ModKit, run Lua there, start the tests of
// mods and read the UE4SS log.
//
// The game side is dctmk/mcp.lua. It is off unless DCTMods/mcp.txt says "on". This program talks to it through two
// files in DCTMods/_mcp: request.json and response.json, each written to a .tmp file and renamed. One request at a
// time. Nothing leaves this PC.
//
// Folders: next to the ModKit this exe sits in ue4ss/Mods/DCTModKit/mcp, seven folders below the game folder.
// --game <folder> or DCT_GAME_DIR set another game folder, DCT_MODS_DIR another mods folder.
#include <windows.h>
#include <tlhelp32.h>
#include <sddl.h>
#include <cctype>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <fcntl.h>
#include <io.h>
#include <iostream>
#include <map>
#include <memory>
#include <string>
#include <vector>

static const char* kVersion = "0.8.8";

// JSON -----------------------------------------------------------------------------------------------------------

struct Json {
  enum Type { Null, Bool, Number, String, Array, Object } type = Null;
  bool b = false;
  std::string s;                                       // String, or the text of a Number
  std::vector<Json> a;                                 // Array
  std::vector<std::pair<std::string, Json>> o;         // Object
  const Json* get(const char* key) const {
    if (type != Object) return nullptr;
    for (auto& kv : o) if (kv.first == key) return &kv.second;
    return nullptr;
  }
  std::string str(const char* key, const std::string& def = "") const {
    const Json* v = get(key);
    return v && v->type == String ? v->s : def;
  }
  double num(const char* key, double def) const {
    const Json* v = get(key);
    return v && v->type == Number ? atof(v->s.c_str()) : def;
  }
};

struct Parser {
  const std::string& t;
  size_t i = 0;
  bool bad = false;
  explicit Parser(const std::string& text) : t(text) {}
  void ws() { while (i < t.size() && (t[i] == ' ' || t[i] == '\t' || t[i] == '\n' || t[i] == '\r')) ++i; }
  bool lit(const char* w) {
    size_t n = strlen(w);
    if (t.compare(i, n, w) == 0) { i += n; return true; }
    return false;
  }
  static void put_utf8(std::string& out, unsigned cp) {
    if (cp < 0x80) out += static_cast<char>(cp);
    else if (cp < 0x800) { out += static_cast<char>(0xC0 | (cp >> 6)); out += static_cast<char>(0x80 | (cp & 0x3F)); }
    else if (cp < 0x10000) {
      out += static_cast<char>(0xE0 | (cp >> 12)); out += static_cast<char>(0x80 | ((cp >> 6) & 0x3F));
      out += static_cast<char>(0x80 | (cp & 0x3F));
    } else {
      out += static_cast<char>(0xF0 | (cp >> 18)); out += static_cast<char>(0x80 | ((cp >> 12) & 0x3F));
      out += static_cast<char>(0x80 | ((cp >> 6) & 0x3F)); out += static_cast<char>(0x80 | (cp & 0x3F));
    }
  }
  unsigned hex4() {
    if (i + 4 > t.size()) { bad = true; return 0; }
    for (size_t k = i; k < i + 4; ++k)
      if (!isxdigit(static_cast<unsigned char>(t[k]))) { bad = true; return 0; }
    unsigned v = static_cast<unsigned>(strtoul(t.substr(i, 4).c_str(), nullptr, 16));
    i += 4;
    return v;
  }
  bool string(std::string& out) {
    if (i >= t.size() || t[i] != '"') return false;
    ++i;
    while (i < t.size()) {
      char c = t[i++];
      if (c == '"') return true;
      if (c != '\\') { out += c; continue; }
      if (i >= t.size()) return false;
      char e = t[i++];
      switch (e) {
        case 'n': out += '\n'; break;
        case 't': out += '\t'; break;
        case 'r': out += '\r'; break;
        case 'b': out += '\b'; break;
        case 'f': out += '\f'; break;
        case 'u': {
          unsigned cp = hex4();
          if (cp >= 0xD800 && cp < 0xDC00 && t.compare(i, 2, "\\u") == 0) {
            i += 2;
            unsigned lo = hex4();
            cp = 0x10000 + ((cp - 0xD800) << 10) + (lo - 0xDC00);
          }
          put_utf8(out, cp);
          break;
        }
        default: out += e;
      }
    }
    return false;
  }
  Json value(int depth = 0) {
    Json v;
    ws();
    if (depth > 64 || i >= t.size()) { bad = true; return v; }
    char c = t[i];
    if (c == '{') {
      v.type = Json::Object;
      ++i; ws();
      if (i < t.size() && t[i] == '}') { ++i; return v; }
      while (!bad) {
        ws();
        std::string k;
        if (!string(k)) { bad = true; break; }
        ws();
        if (i >= t.size() || t[i] != ':') { bad = true; break; }
        ++i;
        v.o.emplace_back(k, value(depth + 1));
        ws();
        if (i < t.size() && t[i] == ',') { ++i; continue; }
        if (i < t.size() && t[i] == '}') { ++i; break; }
        bad = true;
      }
    } else if (c == '[') {
      v.type = Json::Array;
      ++i; ws();
      if (i < t.size() && t[i] == ']') { ++i; return v; }
      while (!bad) {
        v.a.push_back(value(depth + 1));
        ws();
        if (i < t.size() && t[i] == ',') { ++i; continue; }
        if (i < t.size() && t[i] == ']') { ++i; break; }
        bad = true;
      }
    } else if (c == '"') {
      v.type = Json::String;
      if (!string(v.s)) bad = true;
    } else if (lit("true")) { v.type = Json::Bool; v.b = true; }
    else if (lit("false")) { v.type = Json::Bool; }
    else if (lit("null")) { v.type = Json::Null; }
    else {
      size_t st = i;
      while (i < t.size() && strchr("+-0123456789.eE", t[i])) ++i;
      if (i == st) { bad = true; return v; }
      v.type = Json::Number;
      v.s = t.substr(st, i - st);
      // the whole token must be a number: it is passed on to the game as it is
      char* end = nullptr;
      strtod(v.s.c_str(), &end);
      if (!end || *end != '\0') bad = true;
    }
    return v;
  }
};

// Text as a JSON string. Invalid UTF-8 bytes become '?', so the output is always valid JSON.
static std::string quote(const std::string& s) {
  std::string out = "\"";
  for (size_t i = 0; i < s.size();) {
    unsigned char c = static_cast<unsigned char>(s[i]);
    if (c < 0x80) {
      switch (c) {
        case '"': out += "\\\""; break;
        case '\\': out += "\\\\"; break;
        case '\n': out += "\\n"; break;
        case '\r': out += "\\r"; break;
        case '\t': out += "\\t"; break;
        default:
          if (c < 0x20) { char b[8]; snprintf(b, sizeof b, "\\u%04x", c); out += b; }
          else out += static_cast<char>(c);
      }
      ++i;
      continue;
    }
    int n = c >= 0xF0 && c < 0xF5 ? 4 : c >= 0xE0 ? 3 : c >= 0xC2 && c < 0xE0 ? 2 : 0;
    bool ok = n > 0 && i + n <= s.size();
    for (int k = 1; ok && k < n; ++k) ok = (static_cast<unsigned char>(s[i + k]) & 0xC0) == 0x80;
    if (ok) { out.append(s, i, n); i += n; }
    else { out += '?'; ++i; }
  }
  return out + "\"";
}

static std::string dump(const Json& v) {
  switch (v.type) {
    case Json::Null: return "null";
    case Json::Bool: return v.b ? "true" : "false";
    case Json::Number: return v.s;
    case Json::String: return quote(v.s);
    case Json::Array: {
      std::string r = "[";
      for (size_t k = 0; k < v.a.size(); ++k) r += (k ? "," : "") + dump(v.a[k]);
      return r + "]";
    }
    case Json::Object: {
      std::string r = "{";
      for (size_t k = 0; k < v.o.size(); ++k) r += (k ? "," : "") + quote(v.o[k].first) + ":" + dump(v.o[k].second);
      return r + "}";
    }
  }
  return "null";
}

// Files and folders ----------------------------------------------------------------------------------------------

static std::string narrow(const std::wstring& w) {
  if (w.empty()) return "";
  int n = WideCharToMultiByte(CP_UTF8, 0, w.data(), static_cast<int>(w.size()), nullptr, 0, nullptr, nullptr);
  std::string s(n, '\0');
  WideCharToMultiByte(CP_UTF8, 0, w.data(), static_cast<int>(w.size()), s.data(), n, nullptr, nullptr);
  return s;
}

static bool read_file(const std::wstring& path, std::string& out) {
  HANDLE h = CreateFileW(path.c_str(), GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE, nullptr,
                         OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, nullptr);
  if (h == INVALID_HANDLE_VALUE) return false;
  LARGE_INTEGER size;
  GetFileSizeEx(h, &size);
  out.assign(static_cast<size_t>(size.QuadPart), '\0');
  DWORD got = 0;
  bool ok = size.QuadPart == 0 || (ReadFile(h, out.data(), static_cast<DWORD>(size.QuadPart), &got, nullptr) &&
                                   got == size.QuadPart);
  CloseHandle(h);
  return ok;
}

static bool write_file(const std::wstring& path, const std::string& data) {
  HANDLE h = CreateFileW(path.c_str(), GENERIC_WRITE, 0, nullptr, CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, nullptr);
  if (h == INVALID_HANDLE_VALUE) return false;
  DWORD put = 0;
  bool ok = WriteFile(h, data.data(), static_cast<DWORD>(data.size()), &put, nullptr) && put == data.size();
  CloseHandle(h);
  return ok;
}

static std::wstring g_game, g_mods, g_bridge, g_log;
// The game's process. DCT_GAME_EXE names another one (for tests of the server).
static std::wstring g_game_exe = L"AITycoon-Win64-Shipping.exe";

static std::wstring up(std::wstring p, int levels) {
  for (int k = 0; k < levels; ++k) {
    size_t s = p.find_last_of(L"\\/");
    if (s == std::wstring::npos) return p;
    p.resize(s);
  }
  return p;
}

static void find_folders(int argc, wchar_t** argv) {
  for (int k = 1; k + 1 < argc; ++k)
    if (wcscmp(argv[k], L"--game") == 0) g_game = argv[k + 1];
  wchar_t buf[32768];
  if (g_game.empty() && GetEnvironmentVariableW(L"DCT_GAME_DIR", buf, 32768)) g_game = buf;
  if (g_game.empty()) {
    GetModuleFileNameW(nullptr, buf, 32768);
    g_game = up(buf, 8);   // exe, mcp, DCTModKit, Mods, ue4ss, Win64, Binaries, AITycoon
  }
  g_mods = GetEnvironmentVariableW(L"DCT_MODS_DIR", buf, 32768) ? std::wstring(buf) : g_game + L"\\DCTMods";
  g_bridge = g_mods + L"\\_mcp";
  if (GetEnvironmentVariableW(L"DCT_GAME_EXE", buf, 32768)) g_game_exe = buf;
  g_log = g_game + L"\\AITycoon\\Binaries\\Win64\\ue4ss\\UE4SS.log";
}

static bool game_running() {
  HANDLE snap = CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0);
  if (snap == INVALID_HANDLE_VALUE) return false;
  PROCESSENTRY32W e{};
  e.dwSize = sizeof e;
  bool found = false;
  for (BOOL ok = Process32FirstW(snap, &e); ok && !found; ok = Process32NextW(snap, &e))
    found = _wcsicmp(e.szExeFile, g_game_exe.c_str()) == 0;
  CloseHandle(snap);
  return found;
}

static bool switch_on() {
  std::string s;
  if (!read_file(g_mods + L"\\mcp.txt", s)) return false;
  size_t i = s.find_first_not_of(" \t\r\n\xEF\xBB\xBF");
  if (i == std::string::npos || s.size() < i + 2) return false;
  std::string w = s.substr(i, 3);
  return (_strnicmp(w.c_str(), "on", 2) == 0) && (w.size() == 2 || !isalnum(static_cast<unsigned char>(w[2])));
}

// The game side ----------------------------------------------------------------------------------------------------

// The bridge folder: only this Windows user (and the system) may use it. DCTMods often lets all users write, and
// whoever can write request.json can run code in the game. Set once per server start.
static void lock_bridge() {
  static bool done = false;
  if (done) return;
  done = true;
  HANDLE tok = nullptr;
  if (!OpenProcessToken(GetCurrentProcess(), TOKEN_QUERY, &tok)) return;
  BYTE buf[256];
  DWORD len = 0;
  wchar_t* sid = nullptr;
  if (GetTokenInformation(tok, TokenUser, buf, sizeof buf, &len) &&
      ConvertSidToStringSidW(reinterpret_cast<TOKEN_USER*>(buf)->User.Sid, &sid)) {
    std::wstring sddl = L"D:P(A;OICI;FA;;;SY)(A;OICI;FA;;;" + std::wstring(sid) + L")";
    PSECURITY_DESCRIPTOR sd = nullptr;
    if (ConvertStringSecurityDescriptorToSecurityDescriptorW(sddl.c_str(), SDDL_REVISION_1, &sd, nullptr)) {
      SetFileSecurityW(g_bridge.c_str(), DACL_SECURITY_INFORMATION | PROTECTED_DACL_SECURITY_INFORMATION, sd);
      LocalFree(sd);
    }
    LocalFree(sid);
  }
  CloseHandle(tok);
}

// Starts from the clock: a late answer to a server that ran before can never carry the id of a new request.
static long long g_next_id = 0;

// Sends one request to the game. Returns true and the game's text, or false and why not.
static bool ask_game(const std::string& tool, const Json& args, double timeout_s, std::string& text, bool& tool_ok) {
  tool_ok = false;
  // Nothing to wait for: say so at once.
  if (!game_running()) { text = "The game is not running."; return false; }
  if (!switch_on()) {
    text = "The game runs, but the MCP bridge is off: write \"on\" into " + narrow(g_mods) + "\\mcp.txt and restart the game.";
    return false;
  }
  CreateDirectoryW(g_mods.c_str(), nullptr);
  CreateDirectoryW(g_bridge.c_str(), nullptr);
  lock_bridge();
  std::wstring req = g_bridge + L"\\request.json", resp = g_bridge + L"\\response.json";
  DeleteFileW(resp.c_str());
  long long id = g_next_id++;
  std::string body = "{\"id\":" + std::to_string(id) + ",\"tool\":" + quote(tool) + ",\"args\":" + dump(args) + "}";
  std::wstring tmp = g_bridge + L"\\request.tmp";
  if (!write_file(tmp, body) || !MoveFileExW(tmp.c_str(), req.c_str(), MOVEFILE_REPLACE_EXISTING)) {
    text = "cannot write " + narrow(req);
    return false;
  }
  ULONGLONG end = GetTickCount64() + static_cast<ULONGLONG>(timeout_s * 1000);
  while (GetTickCount64() < end) {
    std::string raw;
    if (read_file(resp, raw) && !raw.empty()) {
      Parser p(raw);
      Json r = p.value();
      // id 0: the game could not read the request (bad JSON); its text says why
      double rid = p.bad ? -1 : r.num("id", -1);
      if (rid == static_cast<double>(id) || rid == 0) {
        DeleteFileW(resp.c_str());
        const Json* ok = r.get("ok");
        tool_ok = ok && ok->type == Json::Bool && ok->b;
        text = r.str("text");
        return true;
      }
    }
    Sleep(50);
  }
  bool taken = GetFileAttributesW(req.c_str()) == INVALID_FILE_ATTRIBUTES;
  DeleteFileW(req.c_str());   // never run it later
  if (!game_running()) text = "The game is not running.";
  else if (!switch_on()) text = "The game runs, but the MCP bridge is off: write \"on\" into " + narrow(g_mods) +
                                "\\mcp.txt and restart the game.";
  else if (taken) text = "The game took the request but did not answer in time (still working, or it failed).";
  else text = "The game did not take the request: the ModKit is not running or the bridge was off at game start "
              "(restart the game after switching it on).";
  return false;
}

// The last max_bytes of a file (all of it when smaller), starting at a whole line.
static bool read_tail(const std::wstring& path, size_t max_bytes, std::string& out) {
  HANDLE h = CreateFileW(path.c_str(), GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE, nullptr,
                         OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, nullptr);
  if (h == INVALID_HANDLE_VALUE) return false;
  LARGE_INTEGER size{};
  GetFileSizeEx(h, &size);
  long long from = size.QuadPart > static_cast<long long>(max_bytes) ? size.QuadPart - static_cast<long long>(max_bytes) : 0;
  LARGE_INTEGER at{};
  at.QuadPart = from;
  SetFilePointerEx(h, at, nullptr, FILE_BEGIN);
  out.assign(static_cast<size_t>(size.QuadPart - from), '\0');
  DWORD got = 0;
  bool ok = out.empty() || (ReadFile(h, out.data(), static_cast<DWORD>(out.size()), &got, nullptr) && got == out.size());
  CloseHandle(h);
  if (ok && from > 0) {
    size_t nl = out.find('\n');
    out.erase(0, nl == std::string::npos ? out.size() : nl + 1);
  }
  return ok;
}

static std::string read_log(int lines, const std::string& filter) {
  std::string all;
  // The end is enough: the last 8 MB (a log of a long session can be much larger)
  if (!read_tail(g_log, 8u << 20, all)) return "cannot read " + narrow(g_log);
  std::vector<std::string> keep;
  std::string lf = filter;
  for (auto& c : lf) c = static_cast<char>(tolower(static_cast<unsigned char>(c)));
  size_t pos = 0;
  while (pos < all.size()) {
    size_t e = all.find('\n', pos);
    if (e == std::string::npos) e = all.size();
    std::string line = all.substr(pos, e - pos);
    if (!line.empty() && line.back() == '\r') line.pop_back();
    pos = e + 1;
    if (!lf.empty()) {
      std::string low = line;
      for (auto& c : low) c = static_cast<char>(tolower(static_cast<unsigned char>(c)));
      if (low.find(lf) == std::string::npos) continue;
    }
    keep.push_back(line);
  }
  size_t from = keep.size() > static_cast<size_t>(lines) ? keep.size() - lines : 0;
  std::string out;
  for (size_t k = from; k < keep.size(); ++k) out += keep[k] + "\n";
  if (out.empty()) out = filter.empty() ? "(the log is empty)" : "(no line contains '" + filter + "')";
  return out;
}

// MCP ------------------------------------------------------------------------------------------------------------

struct Tool { const char* name; const char* description; const char* schema; };

static const Tool kTools[] = {
  {"game_status",
   "State of the running game: ModKit version, world, whether a save is loaded, every mod with its state, "
   "buildables, code patches, longer cables and the number of registered tests.",
   R"J({"type":"object","properties":{}})J"},
  {"run_lua",
   "Runs Lua in the running game, on the game thread, with UE4SS functions and a DCT table (as a mod gets it). "
   "print(...) and show(value) collect output; the values of a single expression or of 'return' are shown. "
   "Example: return #FindAllOf('DCTServerRack'). Keep it short: the game waits while it runs.",
   R"J({"type":"object","properties":{"code":{"type":"string","description":"Lua code"},)J"
   R"J("timeout_seconds":{"type":"number","description":"How long to wait for the answer (default 10)"}},"required":["code"]})J"},
  {"find_objects",
   "Lists the objects of a class in the current world, e.g. DCTServerRack, DCTDistributor, BaquBuildManager.",
   R"J({"type":"object","properties":{"class":{"type":"string"},"limit":{"type":"integer","description":"default 50"}},)J"
   R"J("required":["class"]})J"},
  {"inspect_object",
   "Shows the reflected properties of an object and their values. object: 'first:DCTServerRack', "
   "'DCTServerRack#3' (third object) or a full object path.",
   R"J({"type":"object","properties":{"object":{"type":"string"},"filter":{"type":"string","description":"only properties whose name contains this"},)J"
   R"J("limit":{"type":"integer","description":"default 200"}},"required":["object"]})J"},
  {"run_tests",
   "Runs the tests mods registered with DCT.test(name, fn) in the running game and reports PASS/FAIL with details.",
   R"J({"type":"object","properties":{"mod":{"type":"string","description":"only tests of this mod"},)J"
   R"J("name":{"type":"string","description":"only tests whose name contains this"}}})J"},
  {"read_log",
   "The last lines of the UE4SS log (ModKit and mod messages, errors). Works without the game running.",
   R"J({"type":"object","properties":{"lines":{"type":"integer","description":"default 80"},)J"
   R"J("filter":{"type":"string","description":"only lines containing this (case ignored)"}}})J"},
};

static void send(const std::string& msg) {
  fwrite(msg.data(), 1, msg.size(), stdout);
  fputc('\n', stdout);
  fflush(stdout);
}

static std::string result_text(const std::string& text, bool error) {
  return "{\"content\":[{\"type\":\"text\",\"text\":" + quote(text) + "}],\"isError\":" + (error ? "true" : "false") + "}";
}

static std::string call_tool(const Json& params) {
  std::string name = params.str("name");
  Json args;
  if (const Json* a = params.get("arguments")) args = *a;
  if (args.type != Json::Object) args.type = Json::Object;
  if (name == "read_log") {
    int lines = static_cast<int>(args.num("lines", 80));
    if (lines < 1) lines = 1;
    if (lines > 2000) lines = 2000;
    return result_text(read_log(lines, args.str("filter")), false);
  }
  static const std::map<std::string, std::string> kGame = {
    {"game_status", "status"}, {"run_lua", "lua"}, {"find_objects", "find"}, {"inspect_object", "inspect"},
    {"run_tests", "tests"}};
  auto it = kGame.find(name);
  if (it == kGame.end()) return result_text("unknown tool " + name, true);
  double timeout = args.num("timeout_seconds", 10);
  if (timeout < 1) timeout = 1;
  if (timeout > 120) timeout = 120;
  std::string text;
  bool tool_ok = false;
  if (!ask_game(it->second, args, timeout, text, tool_ok)) return result_text(text, true);
  return result_text(text, !tool_ok);
}

static void handle(const std::string& line) {
  Parser p(line);
  Json msg = p.value();
  if (p.bad || msg.type != Json::Object) {
    send(R"J({"jsonrpc":"2.0","id":null,"error":{"code":-32700,"message":"parse error"}})J");
    return;
  }
  const Json* idv = msg.get("id");
  std::string method = msg.str("method");
  if (!idv) return;   // a notification, e.g. notifications/initialized
  std::string id = dump(*idv);
  Json params;
  if (const Json* pp = msg.get("params")) params = *pp;
  std::string result;
  if (method == "initialize") {
    // A version this server speaks: the client's when it is one of them, else the newest.
    std::string want = params.str("protocolVersion", "2025-06-18");
    if (want != "2025-06-18" && want != "2025-03-26" && want != "2024-11-05") want = "2025-06-18";
    result = "{\"protocolVersion\":" + quote(want) + ",\"capabilities\":{\"tools\":{}},"
             "\"serverInfo\":{\"name\":\"dctmk\",\"version\":" + quote(kVersion) + "},"
             "\"instructions\":" + quote(
               "DataCenter Tycoon with the DCT ModKit. Tools reach the running game through the ModKit; the game "
               "must run with DCTMods/mcp.txt saying \"on\". Start with game_status. run_lua runs on the game "
               "thread: keep code short. read_log works without the game.") + "}";
  } else if (method == "ping") {
    result = "{}";
  } else if (method == "tools/list") {
    result = "{\"tools\":[";
    for (size_t k = 0; k < sizeof kTools / sizeof kTools[0]; ++k) {
      if (k) result += ",";
      result += std::string("{\"name\":") + quote(kTools[k].name) + ",\"description\":" + quote(kTools[k].description) +
                ",\"inputSchema\":" + kTools[k].schema + "}";
    }
    result += "]}";
  } else if (method == "tools/call") {
    result = call_tool(params);
  } else {
    send("{\"jsonrpc\":\"2.0\",\"id\":" + id + ",\"error\":{\"code\":-32601,\"message\":" +
         quote("method not found: " + method) + "}}");
    return;
  }
  send("{\"jsonrpc\":\"2.0\",\"id\":" + id + ",\"result\":" + result + "}");
}

int wmain(int argc, wchar_t** argv) {
  _setmode(_fileno(stdin), _O_BINARY);
  _setmode(_fileno(stdout), _O_BINARY);
  find_folders(argc, argv);
  g_next_id = static_cast<long long>(GetTickCount64() % 100000000000ULL) * 10 + GetCurrentProcessId() % 10 + 1;
  for (int k = 1; k < argc; ++k) {
    if (wcscmp(argv[k], L"--version") == 0) { printf("dctmk_mcp %s\n", kVersion); return 0; }
    if (wcscmp(argv[k], L"--where") == 0) {
      printf("game %s\nmods %s\nlog %s\n", narrow(g_game).c_str(), narrow(g_mods).c_str(), narrow(g_log).c_str());
      return 0;
    }
  }
  std::string line;
  while (std::getline(std::cin, line)) {
    if (!line.empty() && line.back() == '\r') line.pop_back();
    if (line.find_first_not_of(" \t") == std::string::npos) continue;
    handle(line);
  }
  return 0;
}
