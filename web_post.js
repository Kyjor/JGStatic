// Emscripten SDL audio calls dynCall('vi', ...) with a wasm64 pointer passed as a Number.
// wasm64 expects that pointer as a BigInt, so convert integer args and retry.
(function () {
    if (typeof dynCall !== 'function') return;
    var inner = dynCall;
    dynCall = function (sig, ptr, args, promising) {
        args = args || [];
        try {
            return inner(sig, ptr, args, promising);
        } catch (err) {
            if (!(err instanceof TypeError) || String(err).indexOf('BigInt') < 0) throw err;
            var converted = args.map(function (value) {
                return (typeof value === 'number' && Number.isInteger(value)) ? BigInt(value) : value;
            });
            return inner(sig, ptr, converted, promising);
        }
    };
})();
