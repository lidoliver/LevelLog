-- Test-only stand-in for WoW's C_EncodingUtil (base64, zlib via FFI, CBOR), written for this harness.
local ffi = require("ffi")
ffi.cdef[[
typedef struct z_stream_s { const unsigned char *next_in; unsigned avail_in; unsigned long total_in;
  unsigned char *next_out; unsigned avail_out; unsigned long total_out; const char *msg; void *state;
  void *zalloc; void *zfree; void *opaque; int data_type; unsigned long adler; unsigned long reserved; } z_stream;
int inflateInit2_(z_stream *strm, int windowBits, const char *version, int stream_size);
int inflate(z_stream *strm, int flush);
int inflateEnd(z_stream *strm);
]]
local z = ffi.load("z")
local function inflate(s, wbits)
  local strm = ffi.new("z_stream")
  assert(z.inflateInit2_(strm, wbits, "1.2.11", ffi.sizeof(strm)) == 0)
  strm.next_in = ffi.cast("const unsigned char*", s); strm.avail_in = #s
  local out, bufsize = {}, 1 << 16 == nil and 65536 or 65536
  local buf = ffi.new("unsigned char[?]", 65536)
  while true do
    strm.next_out = buf; strm.avail_out = 65536
    local r = z.inflate(strm, 0)
    out[#out+1] = ffi.string(buf, 65536 - strm.avail_out)
    if r == 1 then break end
    if r ~= 0 then z.inflateEnd(strm); return nil end
  end
  z.inflateEnd(strm)
  return table.concat(out)
end
local b64 = {}
do local a = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
  for i = 1, 64 do b64[a:byte(i)] = i - 1 end end
local function decodeBase64(s)
  local out, bits, n = {}, 0, 0
  for i = 1, #s do
    local v = b64[s:byte(i)]
    if v then bits = bits * 64 + v; n = n + 6
      if n >= 8 then n = n - 8; local b = math.floor(bits / 2^n); out[#out+1] = string.char(b); bits = bits - b * 2^n end
    end
  end
  return table.concat(out)
end
local function decodeCBOR(s)
  local pos = 1
  local function byte() local b = s:byte(pos); pos = pos + 1; return b end
  local function uint(info)
    if info < 24 then return info end
    local len = ({[24]=1,[25]=2,[26]=4,[27]=8})[info]
    local v = 0
    for _ = 1, len do v = v * 256 + byte() end
    return v
  end
  local item
  function item()
    local b = byte(); local major, info = math.floor(b / 32), b % 32
    if major == 0 then return uint(info)
    elseif major == 1 then return -1 - uint(info)
    elseif major == 2 or major == 3 then local n = uint(info); local v = s:sub(pos, pos + n - 1); pos = pos + n; return v
    elseif major == 4 then local n = uint(info); local t = {}; for i = 1, n do t[i] = item() end; return t
    elseif major == 5 then local n = uint(info); local t = {}; for _ = 1, n do local k = item(); t[k] = item() end; return t
    elseif major == 6 then uint(info); return item()
    else
      if info == 20 then return false elseif info == 21 then return true elseif info == 22 or info == 23 then return nil
      elseif info == 25 then local h = uint(25); local sgn = h >= 32768 and -1 or 1; h = h % 32768
        local e, m = math.floor(h / 1024), h % 1024
        if e == 0 then return sgn * m * 2^-24 elseif e == 31 then return sgn * math.huge end
        return sgn * (1 + m / 1024) * 2^(e - 15)
      elseif info == 26 then local b4 = s:sub(pos, pos + 3); pos = pos + 4
        local f = ffi.new("float[1]"); local c = ffi.new("uint8_t[4]")
        for i = 0, 3 do c[3 - i] = b4:byte(i + 1) end; ffi.copy(f, c, 4); return f[0]
      elseif info == 27 then local b8 = s:sub(pos, pos + 7); pos = pos + 8
        local d = ffi.new("double[1]"); local c = ffi.new("uint8_t[8]")
        for i = 0, 7 do c[7 - i] = b8:byte(i + 1) end; ffi.copy(d, c, 8); return d[0]
      end
      error("cbor simple " .. info)
    end
  end
  return item()
end
C_EncodingUtil = {
  DecodeBase64 = decodeBase64,
  DecompressString = function(s, method) return inflate(s, 15) or inflate(s, -15) or inflate(s, 31) end,
  DeserializeCBOR = decodeCBOR,
}
