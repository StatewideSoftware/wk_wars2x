local root = ( arg and arg[0] or "tests/run.lua" ):gsub( "tests/run%.lua$", "" )
if ( root == "" ) then root = "./" end

local passed, failed = 0, 0

local function read( path )
	local f = assert( io.open( root .. path, "rb" ), "missing file " .. path )
	local s = f:read( "a" )
	f:close()
	return s
end

local function test( name, fn )
	local ok, err = pcall( fn )
	if ( ok ) then
		passed = passed + 1
	else
		failed = failed + 1
		print( "FAIL " .. name .. ": " .. tostring( err ) )
	end
end

local function eq( a, b, msg )
	if ( a ~= b ) then
		error( ( msg or "values differ" ) .. ": expected " .. tostring( b ) .. ", got " .. tostring( a ), 2 )
	end
end

local function luaFiles()
	local list = {}
	local p = io.popen( "cd '" .. root .. "' && find . -name '*.lua' -not -path './.git/*' -not -path './tests/*' | sort" )
	for line in p:lines() do list[#list + 1] = line:gsub( "^%./", "" ) end
	p:close()
	return list
end

local function manifestVersion()
	return read( "fxmanifest.lua" ):match( '\nversion "([^"]+)"' )
end

test( "every resource Lua file compiles", function()
	local files = luaFiles()
	assert( #files > 0, "no Lua files found" )
	for i = 1, #files do
		local chunk, err = load( read( files[i] ), "@" .. files[i] )
		assert( chunk, err )
	end
end )

test( "manifest version matches version.json", function()
	local json = read( "version.json" ):match( '"version"%s*:%s*"([^"]+)"' )
	eq( manifestVersion(), json, "version" )
end )

test( "manifest version carries the statewide suffix", function()
	assert( manifestVersion():match( "^%d+%.%d+%.%d+%-statewide%.%d+$" ), "bad version " .. tostring( manifestVersion() ) )
end )

test( "the version check is the only HTTP request in Lua", function()
	local files = luaFiles()
	local calls = {}
	for i = 1, #files do
		for _ in read( files[i] ):gmatch( "PerformHttpRequest%s*%(" ) do
			calls[#calls + 1] = files[i]
		end
	end
	eq( #calls, 1, "PerformHttpRequest count" )
	eq( calls[1], "sv_version_check.lua", "PerformHttpRequest file" )
	assert( read( "sv_version_check.lua" ):find( "https://raw.githubusercontent.com/StatewideSoftware/wk_wars2x/master/version.json", 1, true ), "version check URL" )
end )

test( "LICENSE is upstream MIT", function()
	local license = read( "LICENSE" )
	assert( license:find( "MIT License", 1, true ) and license:find( "Copyright (c) 2020-2021 WolfKnight", 1, true ), "LICENSE changed" )
end )

-- CASES

print( string.format( "%d passed, %d failed", passed, failed ) )
os.exit( failed == 0 and 0 or 1 )
