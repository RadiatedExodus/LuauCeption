--!strict
local buffer_read_f64 = buffer.readf64

local buffer_write_u32 = buffer.writeu32

local TRANSMUTE_N64 = buffer.create(8)

local function into_bits_i64(source_1: number, source_2: number): number
	buffer_write_u32(TRANSMUTE_N64, 0, source_1)
	buffer_write_u32(TRANSMUTE_N64, 4, source_2)

	return buffer_read_f64(TRANSMUTE_N64, 0)
end

local buffer_read_u32 = buffer.readu32

local buffer_write_f32 = buffer.writef32

local function into_bits_f32(source: number): number
	buffer_write_f32(TRANSMUTE_N64, 0, source)

	return buffer_read_u32(TRANSMUTE_N64, 0)
end

local bit32_or = bit32.bor

local buffer_write_f64 = buffer.writef64

local function from_bits_i64(source: number): (number, number)
	buffer_write_f64(TRANSMUTE_N64, 0, source)

	return buffer_read_u32(TRANSMUTE_N64, 0), buffer_read_u32(TRANSMUTE_N64, 4)
end

local bit32_not = bit32.bnot

local buffer_read_i8 = buffer.readi8

local function convert_f64_to_u64(source: number): number
	local source_1 = bit32_or(source % 0x1_0000_0000, 0)
	local source_2 = bit32_or(source / 0x1_0000_0000, 0)

	source = into_bits_i64(source_1, source_2)

	return source
end

local function rt_convert_u64_to_f64(source: number): number
	local source_1, source_2 = from_bits_i64(source)

	return source_1 + source_2 * 0x1_0000_0000
end

local function is_positive(source: number): boolean
	buffer_write_f64(TRANSMUTE_N64, 0, source)

	return buffer_read_i8(TRANSMUTE_N64, 7) >= 0
end

local function negate_i64(source: number): number
	local source_1, source_2 = from_bits_i64(source)

	source_1 = bit32_not(source_1) + 1
	source_2 = bit32_not(source_2)

	if source_1 >= 0x1_0000_0000 then
		source_1 = source_1 - 0x1_0000_0000
		source_2 = source_2 + 1
	end

	if source_2 >= 0x1_0000_0000 then
		source_2 = source_2 - 0x1_0000_0000
	end

	source = into_bits_i64(source_1, source_2)

	return source
end

local function rt_convert_s64_to_f64(source: number): number
	if is_positive(source) then
		source = rt_convert_u64_to_f64(source)
	else
		source = negate_i64(source)
		source = rt_convert_u64_to_f64(source)
		source = -source
	end

	return source
end

local math_modf = math.modf

local function rt_truncate_f64_to_u64(source: number): number
	source = math_modf(source)

	if source >= 2 ^ 64 or source < 0 then
		error("integer overflow")
	elseif source ~= source then
		error("invalid conversion to integer")
	end

	source = convert_f64_to_u64(source)

	return source
end

local function rt_store_i64(destination: buffer, offset: number, source: number)
	local source_1, source_2 = from_bits_i64(source)

	buffer_write_u32(destination, offset + 4, source_2)
	buffer_write_u32(destination, offset, source_1)
end

return {
    into_bits_f32 = into_bits_f32,
    rt_convert_s64_to_f64 = rt_convert_s64_to_f64,
    rt_store_i64 = rt_store_i64,
    rt_truncate_f64_to_u64 = rt_truncate_f64_to_u64,
}
