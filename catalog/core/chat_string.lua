-- chat_string.lua -- A String field of a protocol extension's packet
-- Copyright (C) 2026 Fran6nd. GPL-3.0-or-later; see LICENSE.
--
-- Pure Lua, no server API. The extensions whose packets carry text a
-- client draws as chat (Pie Menu, Command Completion) define it the same
-- way: NUL-terminated, encoded as a Chat Message is -- Code Page 437, or
-- UTF-8 behind the 0xff prefix of UTF-8 Chat.
local S = {};

-- Well-formed UTF-8 as RFC 3629 has it: no overlong forms, no UTF-16
-- surrogates, nothing past U+10FFFF. That is the specs' bar: a Pie Menu,
-- say, is refused WHOLE when one string behind the 0xff prefix is not,
-- so one bad byte in one tooltip would cost the player every pie.
-- Checked here, never there.
function S.utf8_valid(s)
	local i, n = 1, #s;

	while (i <= n) do
		local c = string.byte(s, i);
		local need, lo, hi = 0, 0x80, 0xbf;

		if (c < 0x80) then
			need = 0;
		elseif (c >= 0xc2 and c <= 0xdf) then
			need = 1;
		elseif (c == 0xe0) then
			need, lo = 2, 0xa0;       -- else overlong
		elseif (c >= 0xe1 and c <= 0xef) then
			need = 2;
			if (c == 0xed) then hi = 0x9f; end -- else a surrogate
		elseif (c == 0xf0) then
			need, lo = 3, 0x90;       -- else overlong
		elseif (c >= 0xf1 and c <= 0xf3) then
			need = 3;
		elseif (c == 0xf4) then
			need, hi = 3, 0x8f;       -- else past U+10FFFF
		else
			return false;             -- 0x80-0xc1, 0xf5-0xff
		end

		if (i + need > n) then
			return false;
		end
		for k = 1, need do
			local d = string.byte(s, i + k);
			-- only the first continuation byte has the narrowed range
			local l, h = 0x80, 0xbf;
			if (k == 1) then l, h = lo, hi; end
			if (d < l or d > h) then
				return false;
			end
		end

		i = i + 1 + need;
	end

	return true;
end

-- One String field on the wire: the bytes, NUL included, or nil and why.
--
-- Lua strings in LSd are UTF-8. Printable ASCII is the same bytes in
-- Code Page 437, so it goes as it is; anything else goes as UTF-8 behind
-- the 0xff prefix of UTF-8 Chat. Sending it raw would be read as CP437
-- and come out as box drawing, and converting to CP437 would lose every
-- character it does not have -- whereas a client parsing such a packet
-- must accept the prefix, since the specs define its strings by it.
--
-- Which also routes colour codes right. 0x01-0x1f are colours in UTF-8
-- and symbols in CP437, and these strings are drawn as chat, colour
-- codes included, so one carrying a code goes the UTF-8 way where it
-- means the colour it was written as.
--
-- is_text: the client sends this string back as chat (a Pie Menu Text),
-- so it must not carry 0x01-0x1f at all: re-encoded on the way, a symbol
-- would turn into a colour or the other way round. And no string may
-- carry a NUL, which would end it early and leave the rest of the packet
-- misaligned.
function S.encode(s, is_text)
	if (type(s) ~= "string") then
		return nil, "not a string";
	end
	if (string.find(s, "\0", 1, true)) then
		return nil, "contains a NUL byte";
	end
	if (not S.utf8_valid(s)) then
		return nil, "is not well-formed UTF-8";
	end
	if (is_text and string.find(s, "[\1-\31]")) then
		return nil, "a text may not contain control bytes 0x01-0x1f";
	end

	if (string.find(s, "[^\32-\126]") == nil) then
		return s .. "\0";
	end
	return "\255" .. s .. "\0";
end

return S;
