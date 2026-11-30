-- bit: the older bitwise API that CC programs still call, on top of bit32.

function band(a, b) return bit32.band(a, b) end
function bor(a, b) return bit32.bor(a, b) end
function bxor(a, b) return bit32.bxor(a, b) end
function bnot(a) return bit32.bnot(a) end
function blshift(a, n) return bit32.lshift(a, n) end
-- Arithmetic (sign-keeping) and logical right shifts.
function brshift(a, n) return bit32.arshift(a, n) end
function blogic_rshift(a, n) return bit32.rshift(a, n) end
