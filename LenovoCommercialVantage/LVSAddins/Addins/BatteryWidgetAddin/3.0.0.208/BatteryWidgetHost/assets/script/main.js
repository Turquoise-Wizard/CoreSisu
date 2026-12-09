/******/ (() => { // webpackBootstrap
/******/ 	"use strict";
var __webpack_exports__ = {};

// UNUSED EXPORTS: result

;// CONCATENATED MODULE: ./src/win32-winrt-shim/shim-context.ts
function getVantageAPIProxy() {
    try {
        var win_1 = window.top;
        if (win_1.chrome.webview.hostObjects.sync.vantageAPI) {
            return new /** @class */ (function () {
                function class_1() {
                }
                Object.defineProperty(class_1.prototype, "vantageSyncAPI", {
                    get: function () {
                        return win_1.chrome.webview.hostObjects.sync.vantageAPI;
                    },
                    enumerable: false,
                    configurable: true
                });
                Object.defineProperty(class_1.prototype, "vantageAsyncAPI", {
                    get: function () {
                        return win_1.chrome.webview.hostObjects.sync.vantageAPI;
                    },
                    enumerable: false,
                    configurable: true
                });
                return class_1;
            }());
        }
    }
    catch (ex) { }
    console.log("winRT API is not availabe for ".concat(window.location.host));
    return null;
}
var shimContext = getVantageAPIProxy();

;// CONCATENATED MODULE: ./src/win32-winrt-shim/shell-injection/Logger.ts

var Logger = /** @class */ (function () {
    function Logger() {
    }
    Logger.setup = function (fileName) {
        // do nothing
    };
    Logger.trace = function (message) {
        shimContext.vantageSyncAPI.Logger.Trace(message);
    };
    Logger.debug = function (message) {
        shimContext.vantageSyncAPI.Logger.Debug(message);
    };
    Logger.info = function (message) {
        shimContext.vantageSyncAPI.Logger.Info(message);
    };
    Logger.warn = function (message) {
        shimContext.vantageSyncAPI.Logger.Warn(message);
    };
    Logger.error = function (message) {
        shimContext.vantageSyncAPI.Logger.Error(message);
    };
    Logger.fatal = function (message) {
        shimContext.vantageSyncAPI.Logger.Fatal(message);
    };
    return Logger;
}());


;// CONCATENATED MODULE: ./src/win32-winrt-shim/utils/utils.ts
var __spreadArray = (undefined && undefined.__spreadArray) || function (to, from, pack) {
    if (pack || arguments.length === 2) for (var i = 0, l = from.length, ar; i < l; i++) {
        if (ar || !(i in from)) {
            if (!ar) ar = Array.prototype.slice.call(from, 0, i);
            ar[i] = from[i];
        }
    }
    return to.concat(ar || Array.prototype.slice.call(from));
};
function promisize(shimApi, args, mayExeception) {
    if (mayExeception === void 0) { mayExeception = false; }
    return new Promise(function (resolve, reject) {
        try {
            var successCallback = function (result) {
                // console.log(`promisize - resovled: ${JSON.stringify(args)} - ${result}`);
                resolve(result);
            };
            var exeptionCallback = function (error) {
                reject(safeJsonParse(error));
            };
            var callbacks = mayExeception ? [successCallback, exeptionCallback] : [successCallback];
            shimApi.async().apply(void 0, __spreadArray(__spreadArray([], args, false), callbacks, false));
        }
        catch (ex) {
            console.error("promisize - reject ".concat(JSON.stringify(args)), ex);
            reject(ex.message);
        }
    });
}
function safeJsonParse(val) {
    try {
        if (typeof val !== 'string') {
            return val;
        }
        return JSON.parse(val);
    }
    catch (_a) {
    }
    return val;
}
function capitalizeFirstLetter(str) {
    return str[0].toUpperCase() + str.slice(1);
}
function delayPropertyCreation(object, propertyName, propertyCallback) {
    var value = propertyCallback();
    Object.defineProperty(object, propertyName, {
        configurable: true,
        enumerable: true,
        writable: true,
        value: value,
    });
    return value;
}
function copyProperties(target, source) {
    var allProperties = Object.getOwnPropertyNames(source)
        .concat(Object.getOwnPropertyNames(source.__proto__))
        .filter(function (property) {
        return property !== 'constructor';
    });
    allProperties.forEach(function (property) {
        target[property] = source[property];
    });
}

;// CONCATENATED MODULE: ./src/win32-winrt-shim/shell-injection/metrics.ts
var __awaiter = (undefined && undefined.__awaiter) || function (thisArg, _arguments, P, generator) {
    function adopt(value) { return value instanceof P ? value : new P(function (resolve) { resolve(value); }); }
    return new (P || (P = Promise))(function (resolve, reject) {
        function fulfilled(value) { try { step(generator.next(value)); } catch (e) { reject(e); } }
        function rejected(value) { try { step(generator["throw"](value)); } catch (e) { reject(e); } }
        function step(result) { result.done ? resolve(result.value) : adopt(result.value).then(fulfilled, rejected); }
        step((generator = generator.apply(thisArg, _arguments || [])).next());
    });
};
var __generator = (undefined && undefined.__generator) || function (thisArg, body) {
    var _ = { label: 0, sent: function() { if (t[0] & 1) throw t[1]; return t[1]; }, trys: [], ops: [] }, f, y, t, g;
    return g = { next: verb(0), "throw": verb(1), "return": verb(2) }, typeof Symbol === "function" && (g[Symbol.iterator] = function() { return this; }), g;
    function verb(n) { return function (v) { return step([n, v]); }; }
    function step(op) {
        if (f) throw new TypeError("Generator is already executing.");
        while (_) try {
            if (f = 1, y && (t = op[0] & 2 ? y["return"] : op[0] ? y["throw"] || ((t = y["return"]) && t.call(y), 0) : y.next) && !(t = t.call(y, op[1])).done) return t;
            if (y = 0, t) op = [op[0] & 2, t.value];
            switch (op[0]) {
                case 0: case 1: t = op; break;
                case 4: _.label++; return { value: op[1], done: false };
                case 5: _.label++; y = op[1]; op = [0]; continue;
                case 7: op = _.ops.pop(); _.trys.pop(); continue;
                default:
                    if (!(t = _.trys, t = t.length > 0 && t[t.length - 1]) && (op[0] === 6 || op[0] === 2)) { _ = 0; continue; }
                    if (op[0] === 3 && (!t || (op[1] > t[0] && op[1] < t[3]))) { _.label = op[1]; break; }
                    if (op[0] === 6 && _.label < t[1]) { _.label = t[1]; t = op; break; }
                    if (t && _.label < t[2]) { _.label = t[2]; _.ops.push(op); break; }
                    if (t[2]) _.ops.pop();
                    _.trys.pop(); continue;
            }
            op = body.call(thisArg, _);
        } catch (e) { op = [6, e]; y = 0; } finally { f = t = 0; }
        if (op[0] & 5) throw op[1]; return { value: op[0] ? op[1] : void 0, done: true };
    }
};


var MetricsClient = /** @class */ (function () {
    function MetricsClient() {
        this.initClient = false;
    }
    Object.defineProperty(MetricsClient.prototype, "maxRetryCount", {
        get: function () {
            return shimContext.vantageSyncAPI.MetricsClient.MaxRetryCount;
        },
        set: function (value) {
            shimContext.vantageSyncAPI.MetricsClient.MaxRetryCount = value;
        },
        enumerable: false,
        configurable: true
    });
    Object.defineProperty(MetricsClient.prototype, "enabled", {
        get: function () {
            return shimContext.vantageSyncAPI.MetricsClient.Enabled;
        },
        enumerable: false,
        configurable: true
    });
    MetricsClient.prototype.isInit = function () {
        return this.initClient;
    };
    MetricsClient.prototype.setMetricsEnabled = function (value) {
        shimContext.vantageSyncAPI.MetricsClient.Enabled = value;
    };
    MetricsClient.prototype.sendAsync = function (metricData) {
        return __awaiter(this, void 0, void 0, function () {
            return __generator(this, function (_a) {
                switch (_a.label) {
                    case 0: return [4 /*yield*/, shimContext.vantageSyncAPI.MetricsClient.SendAsync(metricData)];
                    case 1: 
                    // make it awaitable to keep the interface signature
                    return [2 /*return*/, _a.sent()];
                }
            });
        });
    };
    MetricsClient.prototype.sendAsyncEx = function (metricData, options) {
        return __awaiter(this, void 0, void 0, function () {
            return __generator(this, function (_a) {
                switch (_a.label) {
                    case 0: return [4 /*yield*/, shimContext.vantageSyncAPI.MetricsClient.SendAsyncEx(metricData, options)];
                    case 1: 
                    // make it awaitable to keep the interface signature
                    return [2 /*return*/, _a.sent()];
                }
            });
        });
    };
    MetricsClient.prototype.getGuid = function () {
        return shimContext.vantageSyncAPI.MetricsClient.GetGuid();
    };
    // ReSharper disable once InconsistentNaming
    MetricsClient.prototype.getHashForDeviceID = function (serialNumber) {
        return shimContext.vantageSyncAPI.MetricsClient.GetHashForDeviceID(serialNumber);
    };
    MetricsClient.prototype.init = function (ludpUrl) {
        this.initClient = true;
        return shimContext.vantageSyncAPI.MetricsClient.Init(ludpUrl);
    };
    return MetricsClient;
}());

var SvcInstallationMetricsHelper = /** @class */ (function () {
    function SvcInstallationMetricsHelper() {
    }
    Object.defineProperty(SvcInstallationMetricsHelper.prototype, "needReportError", {
        get: function () {
            return shimContext.vantageSyncAPI.MetricsClient.needReportError;
        },
        enumerable: false,
        configurable: true
    });
    SvcInstallationMetricsHelper.prototype.sendFinishMetric = function (allow) {
        shimContext.vantageSyncAPI.MetricsClient.SendFinishMetric(allow);
    };
    return SvcInstallationMetricsHelper;
}());
var Metrics = /** @class */ (function () {
    function Metrics() {
        this.Helper = new (/** @class */ (function () {
            function class_1() {
                this.MetricsUtil = new (/** @class */ (function () {
                    function class_2() {
                        this.appSessionId = shimContext.vantageSyncAPI.MetricsClient.AppSessionId;
                        this.metricsClient = new MetricsClient();
                    }
                    class_2.prototype.flushQueue = function (metricEnable) {
                        // shimContext.vantageSyncAPI.MetricsClient.FlushQueue(metricEnable);
                    };
                    return class_2;
                }()))();
            }
            Object.defineProperty(class_1.prototype, "SvcInstallationMetricsHelper", {
                get: function () {
                    return delayPropertyCreation(this, 'SvcInstallationMetricsHelper', function () { return new SvcInstallationMetricsHelper(); });
                },
                enumerable: false,
                configurable: true
            });
            ;
            return class_1;
        }()))();
    }
    return Metrics;
}());


;// CONCATENATED MODULE: ./src/win32-winrt-shim/shell-injection/MSStore.ts
var MSStore_awaiter = (undefined && undefined.__awaiter) || function (thisArg, _arguments, P, generator) {
    function adopt(value) { return value instanceof P ? value : new P(function (resolve) { resolve(value); }); }
    return new (P || (P = Promise))(function (resolve, reject) {
        function fulfilled(value) { try { step(generator.next(value)); } catch (e) { reject(e); } }
        function rejected(value) { try { step(generator["throw"](value)); } catch (e) { reject(e); } }
        function step(result) { result.done ? resolve(result.value) : adopt(result.value).then(fulfilled, rejected); }
        step((generator = generator.apply(thisArg, _arguments || [])).next());
    });
};
var MSStore_generator = (undefined && undefined.__generator) || function (thisArg, body) {
    var _ = { label: 0, sent: function() { if (t[0] & 1) throw t[1]; return t[1]; }, trys: [], ops: [] }, f, y, t, g;
    return g = { next: verb(0), "throw": verb(1), "return": verb(2) }, typeof Symbol === "function" && (g[Symbol.iterator] = function() { return this; }), g;
    function verb(n) { return function (v) { return step([n, v]); }; }
    function step(op) {
        if (f) throw new TypeError("Generator is already executing.");
        while (_) try {
            if (f = 1, y && (t = op[0] & 2 ? y["return"] : op[0] ? y["throw"] || ((t = y["return"]) && t.call(y), 0) : y.next) && !(t = t.call(y, op[1])).done) return t;
            if (y = 0, t) op = [op[0] & 2, t.value];
            switch (op[0]) {
                case 0: case 1: t = op; break;
                case 4: _.label++; return { value: op[1], done: false };
                case 5: _.label++; y = op[1]; op = [0]; continue;
                case 7: op = _.ops.pop(); _.trys.pop(); continue;
                default:
                    if (!(t = _.trys, t = t.length > 0 && t[t.length - 1]) && (op[0] === 6 || op[0] === 2)) { _ = 0; continue; }
                    if (op[0] === 3 && (!t || (op[1] > t[0] && op[1] < t[3]))) { _.label = op[1]; break; }
                    if (op[0] === 6 && _.label < t[1]) { _.label = t[1]; t = op; break; }
                    if (t && _.label < t[2]) { _.label = t[2]; _.ops.push(op); break; }
                    if (t[2]) _.ops.pop();
                    _.trys.pop(); continue;
            }
            op = body.call(thisArg, _);
        } catch (e) { op = [6, e]; y = 0; } finally { f = t = 0; }
        if (op[0] & 5) throw op[1]; return { value: op[0] ? op[1] : void 0, done: true };
    }
};


var MSStore = /** @class */ (function () {
    function MSStore() {
    }
    MSStore.isMSStoreRatingSupported = function () {
        return shimContext.vantageSyncAPI.MSStore.IsMSStoreRatingSupported();
    };
    MSStore.isAppInstalledAsync = function (packageFamilyName) {
        return MSStore_awaiter(this, void 0, void 0, function () {
            return MSStore_generator(this, function (_a) {
                return [2 /*return*/, promisize(shimContext.vantageAsyncAPI.MSStore.IsAppInstalledAsync, [
                        packageFamilyName,
                    ])];
            });
        });
    };
    MSStore.launchMSStoreToVantageAsync = function () {
        return MSStore_awaiter(this, void 0, void 0, function () {
            return MSStore_generator(this, function (_a) {
                return [2 /*return*/, promisize(shimContext.vantageAsyncAPI.MSStore.LaunchMSStoreToVantageAsync, [])];
            });
        });
    };
    MSStore.launchMSStoreRatingAsync = function () {
        return MSStore_awaiter(this, void 0, void 0, function () {
            return MSStore_generator(this, function (_a) {
                return [2 /*return*/, promisize(shimContext.vantageAsyncAPI.MSStore.LaunchMSStoreRatingAsync, [])];
            });
        });
    };
    MSStore.isFeedbackHubSupported = function () {
        return MSStore_awaiter(this, void 0, void 0, function () {
            return MSStore_generator(this, function (_a) {
                return [2 /*return*/, promisize(shimContext.vantageAsyncAPI.MSStore.IsFeedbackHubSupported, [])];
            });
        });
    };
    MSStore.launchMSFeedback = function () {
        return MSStore_awaiter(this, void 0, void 0, function () {
            return MSStore_generator(this, function (_a) {
                return [2 /*return*/, promisize(shimContext.vantageAsyncAPI.MSStore.LaunchMSFeedback, [])];
            });
        });
    };
    MSStore.emailToLenovo = function () {
        return MSStore_awaiter(this, void 0, void 0, function () {
            return MSStore_generator(this, function (_a) {
                return [2 /*return*/, promisize(shimContext.vantageAsyncAPI.MSStore.EmailToLenovo, [])];
            });
        });
    };
    return MSStore;
}());


;// CONCATENATED MODULE: ./src/win32-winrt-shim/utils/proxyUtils.ts

function createVantageFunctionProxy(webAppObject, vantageShellObject, properName, skipParsingResultForProps) {
    return new Proxy(webAppObject[properName], {
        apply: function (target, thisArg, argumentsList) {
            var capPropName = capitalizeFirstLetter(properName);
            var retVal;
            try {
                retVal = vantageShellObject[capPropName].apply(null, argumentsList);
            }
            catch (ex) {
                console.log("exception occur when calling ".concat(capPropName, "() -> Args: ").concat(JSON.stringify(argumentsList)));
                throw ex;
            }
            if (skipParsingResultForProps === null || skipParsingResultForProps === void 0 ? void 0 : skipParsingResultForProps.has(properName)) {
                return retVal;
            }
            return safeJsonParse(retVal);
        },
    });
}
function createVantageObjectProxy(webAppClass, vantageShellObject, onXXEventNameList, skipParsingResultForProps) {
    var webAppObject = new webAppClass();
    var eventListener = new VantageEventListener(vantageShellObject, onXXEventNameList ? Array.from(onXXEventNameList) : []);
    return new Proxy(webAppObject, {
        get: function (webAppObject, propIndex) {
            if (!webAppClass.prototype.hasOwnProperty(propIndex)) {
                return webAppObject[propIndex];
            }
            else if (onXXEventNameList === null || onXXEventNameList === void 0 ? void 0 : onXXEventNameList.has(propIndex)) {
                return eventListener.getOnXXCallback(propIndex.slice(2));
            }
            else if (typeof webAppObject[propIndex] === 'function') {
                return createVantageFunctionProxy(webAppObject, vantageShellObject, propIndex, skipParsingResultForProps);
            }
            else {
                return vantageShellObject[propIndex];
            }
        },
        set: function (webAppObject, propIndex, newValue, receiver) {
            if (!webAppClass.prototype.hasOwnProperty(propIndex)) {
                Reflect.set(webAppObject, propIndex, newValue);
            }
            else if (onXXEventNameList === null || onXXEventNameList === void 0 ? void 0 : onXXEventNameList.has(propIndex)) {
                eventListener.setOnXXCallback(propIndex.slice(2), newValue);
            }
            else {
                vantageShellObject[propIndex] = newValue;
            }
            return true;
        },
    });
}
function accessLoggingInterceptor(targetObj) {
    return targetObj;
    // return new Proxy(targetObj, {
    //   get(target: any, prop: string) {
    //     // console.log(`get - ${prop}`);
    //     if (typeof target[prop] === 'object') {
    //       return accessLoggingInterceptor(target[prop]);
    //     } else {
    //       return target[prop];
    //     }
    //   },
    //   set(target: any, prop: string | symbol, value: any, receiver: any) {
    //     // console.log(`set ${prop as string}`);
    //     target[prop] = value;
    //     return true;
    //   },
    // });
}
var EventWrapper = /** @class */ (function () {
    function EventWrapper(shouldParseResult) {
        if (shouldParseResult === void 0) { shouldParseResult = true; }
        var _this = this;
        this.shouldParseResult = shouldParseResult;
        this.addEventCallbackArray = [];
        this.eventCallbackProxy = function (arg) {
            _this.addEventCallbackArray.forEach(function (callback) {
                try {
                    callback(_this.shouldParseResult ? safeJsonParse(arg) : arg);
                }
                catch (ex) {
                    console.error(ex);
                }
            });
        };
    }
    return EventWrapper;
}());
var VantageEventListener = /** @class */ (function () {
    function VantageEventListener(vantageShellObject, onEventNameList, shouldParseResult) {
        if (shouldParseResult === void 0) { shouldParseResult = true; }
        this.vantageShellObject = vantageShellObject;
        this.shouldParseResult = shouldParseResult;
        this.dictionary = {};
    }
    VantageEventListener.prototype.updateEventHandler = function (xxEventName, newCallback) {
        if (!this.dictionary[xxEventName]) {
            this.dictionary[xxEventName] = new EventWrapper(this.shouldParseResult);
        }
        var eventWrapper = this.dictionary[xxEventName];
        var oldCallback = eventWrapper.onXXEventCallback;
        eventWrapper.onXXEventCallback = newCallback;
        if (oldCallback) {
            eventWrapper.addEventCallbackArray = eventWrapper.addEventCallbackArray.filter(function (item) { return item != oldCallback; });
        }
        if (newCallback) {
            eventWrapper.addEventCallbackArray.push(newCallback);
        }
        if (eventWrapper.addEventCallbackArray.length === 0) {
            this.vantageShellObject.RemoveEventListener(xxEventName, eventWrapper.eventCallbackProxy);
        }
        else if (eventWrapper.addEventCallbackArray.length === 1) {
            this.vantageShellObject.AddEventListener(xxEventName, eventWrapper.eventCallbackProxy);
        }
        else {
            // do nothing
        }
    };
    VantageEventListener.prototype.getOnXXCallback = function (xxEventName) {
        var _a;
        return (_a = this.dictionary[xxEventName]) === null || _a === void 0 ? void 0 : _a.onXXEventCallback;
    };
    VantageEventListener.prototype.setOnXXCallback = function (xxEventName, callback) {
        this.updateEventHandler(xxEventName, callback);
    };
    VantageEventListener.prototype.removeEventListener = function (xxEventName, callback) {
        var eventWrapper = this.dictionary[xxEventName];
        if (!callback ||
            !eventWrapper ||
            eventWrapper.addEventCallbackArray.length === 0) {
            return;
        }
        eventWrapper.addEventCallbackArray = eventWrapper.addEventCallbackArray.filter(function (item) { return item != callback; });
        if (eventWrapper.addEventCallbackArray.length === 0) {
            this.vantageShellObject.RemoveEventListener(xxEventName, eventWrapper.eventCallbackProxy);
        }
    };
    VantageEventListener.prototype.addEventListener = function (xxEventName, callback) {
        if (!callback) {
            return;
        }
        if (!this.dictionary[xxEventName]) {
            this.dictionary[xxEventName] = new EventWrapper(this.shouldParseResult);
        }
        var eventWrapper = this.dictionary[xxEventName];
        eventWrapper.addEventCallbackArray.push(callback);
        if (eventWrapper.addEventCallbackArray.length === 1) {
            this.vantageShellObject.AddEventListener(xxEventName, eventWrapper.eventCallbackProxy);
        }
    };
    return VantageEventListener;
}());


;// CONCATENATED MODULE: ./src/win32-winrt-shim/shell-injection/network.ts


var NetworkListener = /** @class */ (function () {
    function NetworkListener() {
    }
    NetworkListener.createProxy = function () {
        return createVantageObjectProxy(NetworkListener, shimContext.vantageSyncAPI.NetworkMonitor, new Set(['onnetworkchanged']), null);
    };
    NetworkListener.prototype.isInternetAccess = function () {
        return true;
    };
    return NetworkListener;
}());

NetworkListener.prototype.onnetworkchanged = undefined;

;// CONCATENATED MODULE: ./src/win32-winrt-shim/shell-injection/settings/audio-client.ts


var AudioClient = /** @class */ (function () {
    function AudioClient() {
        this.onchangecallback = null; // event EventHandler<string>
    }
    AudioClient.getInstance = function () {
        if (!AudioClient._instance) {
            AudioClient._instance = createVantageObjectProxy(AudioClient, shimContext.vantageSyncAPI.AudioClient, new Set(['onchangecallback']), null);
        }
        return AudioClient._instance;
    };
    AudioClient.prototype.startMonitor = function () {
        // do nothing
    };
    AudioClient.prototype.stopMonitor = function () {
        // do nothing
    };
    return AudioClient;
}());

AudioClient.prototype.onchangecallback = null;

;// CONCATENATED MODULE: ./src/win32-winrt-shim/shell-injection/settings/dolby-fusion-rpc-client.ts


var DolbyFusionRpcClient = /** @class */ (function () {
    function DolbyFusionRpcClient() {
        this.oncallback = null; // event EventHandler<string>
    }
    Object.defineProperty(DolbyFusionRpcClient, "instance", {
        get: function () {
            if (!DolbyFusionRpcClient._instance) {
                DolbyFusionRpcClient._instance = createVantageObjectProxy(DolbyFusionRpcClient, shimContext.vantageSyncAPI.DolbyFusionRpcClient, new Set(['oncallback']), new Set(['getProperty', 'setProperty']));
            }
            return DolbyFusionRpcClient._instance;
        },
        enumerable: false,
        configurable: true
    });
    DolbyFusionRpcClient.prototype.connectEndpoint = function () {
        return -1;
    };
    DolbyFusionRpcClient.prototype.disconnectEndpoint = function () {
        // nothing
    };
    DolbyFusionRpcClient.prototype.unRegistryCallback = function () {
        // nothing
    };
    DolbyFusionRpcClient.prototype.registryCallback = function () {
        // nothing
    };
    DolbyFusionRpcClient.prototype.getDolbyFusionSupported = function () {
        return true;
    };
    DolbyFusionRpcClient.prototype.getVersion = function () {
        var pV1 = 0;
        var pV2 = 0;
        var pV3 = 0;
        var pV4 = 0;
        return {
            pV1: pV1,
            pV2: pV2,
            pV3: pV3,
            pV4: pV4,
        };
    };
    DolbyFusionRpcClient.prototype.getProperty = function (name) {
        return JSON.stringify({ success: false, message: 'GetProperty error' });
    };
    DolbyFusionRpcClient.prototype.setProperty = function (inJson) {
        return JSON.stringify({ success: false, message: 'setProperty error' });
    };
    DolbyFusionRpcClient.prototype.onPropertyChanged = function (json) {
        // do nothing
    };
    return DolbyFusionRpcClient;
}());

DolbyFusionRpcClient.prototype.oncallback = null;

;// CONCATENATED MODULE: ./src/win32-winrt-shim/shell-injection/settings/dolby-rpc-client.ts


var DolbyRpcClient = /** @class */ (function () {
    function DolbyRpcClient() {
        this.oncallback = null;
    }
    Object.defineProperty(DolbyRpcClient, "instance", {
        get: function () {
            if (!DolbyRpcClient._instance) {
                DolbyRpcClient._instance = createVantageObjectProxy(DolbyRpcClient, shimContext.vantageSyncAPI.DolbyRpcClient, new Set(['oncallback']), null);
            }
            return DolbyRpcClient._instance;
        },
        enumerable: false,
        configurable: true
    });
    DolbyRpcClient.prototype.registerCallback = function (callback) {
        // do nothing
    };
    DolbyRpcClient.prototype.getDolbyHSASupported = function () {
        return false;
    };
    DolbyRpcClient.prototype.getDynamicSupported = function () {
        return false;
    };
    DolbyRpcClient.prototype.getDolbyProfile = function () {
        return -1;
    };
    DolbyRpcClient.prototype.setDolbyProfile = function (mode) {
        return false;
    };
    DolbyRpcClient.prototype.getDolbyState = function () {
        return false;
    };
    DolbyRpcClient.prototype.setDolbyState = function (enabled) {
        return false;
    };
    return DolbyRpcClient;
}());

DolbyRpcClient.prototype.oncallback = null;

;// CONCATENATED MODULE: ./src/win32-winrt-shim/shell-injection/settings/forte-rpc-client.ts


var ForteRpcClient = /** @class */ (function () {
    function ForteRpcClient() {
        this.oncallback = null; // event EventHandler<string>
        this.isForteHSASupport = false;
        this.isForteBFSupport = false;
        this.isForteFFPSupport = false;
        this.isForteVRSupport = false;
        this.isForteKSSSupport = false;
        this.isForteVESupport = false;
        this.isForteBYPASSSupport = false;
        this.isFortePrivateSupport = false;
        this.isForteSharedSupport = false;
        this.isForteEnvrionmentSupport = false;
        this.isFortePrivateVisible = false;
        this.isForteSharedVisible = false;
        this.isForteEnvrionmentVisible = false;
        this.isClassicLayout = false;
        this.tick = 100;
        this.errorCode = 0; // ForteErrorCode  ForteErrorCode.Unknown;
    }
    ForteRpcClient.getInstance = function () {
        if (!ForteRpcClient._instance) {
            ForteRpcClient._instance = createVantageObjectProxy(ForteRpcClient, shimContext.vantageSyncAPI.ForteRpcClient, new Set(['oncallback']), null);
        }
        return ForteRpcClient._instance;
    };
    ForteRpcClient.getInstanceAsync = function () {
        return Promise.resolve(new ForteRpcClient());
    };
    ForteRpcClient.prototype.registerCallback = function () {
        // do nothing
    };
    ForteRpcClient.prototype.unregisterCallback = function () {
        // do nothing
    };
    ForteRpcClient.prototype.getHSASupported = function () {
        return false;
    };
    ForteRpcClient.prototype.getUIVersion = function () {
        return '';
    };
    ForteRpcClient.prototype.getForteVREnabled = function () {
        return false;
    };
    ForteRpcClient.prototype.getForteFFPEnabled = function () {
        return false;
    };
    ForteRpcClient.prototype.getForteBFEnabled = function () {
        return false;
    };
    ForteRpcClient.prototype.getForteKSSEnabled = function () {
        return false;
    };
    ForteRpcClient.prototype.getForteVEEnabled = function () {
        return false;
    };
    ForteRpcClient.prototype.getForteBYPASSEnabled = function () {
        return false;
    };
    ForteRpcClient.prototype.setForteKSSEnabled = function (enabled) {
        return false;
    };
    ForteRpcClient.prototype.setForteVEEnabled = function (enabled) {
        return false;
    };
    ForteRpcClient.prototype.setForteBYPASSEnabled = function (enabled) {
        return false;
    };
    ForteRpcClient.prototype.getCurrentMode = function () {
        return '';
    };
    ForteRpcClient.prototype.setPrivateMode = function (enabled) {
        return false;
    };
    ForteRpcClient.prototype.setSharedMode = function (enabled) {
        return false;
    };
    ForteRpcClient.prototype.setEnvironmentalMode = function (enabled) {
        return false;
    };
    ForteRpcClient.prototype.setForteOptimizationModeAsync = function (key) {
        return true;
    };
    return ForteRpcClient;
}());

ForteRpcClient.prototype.oncallback = null;
ForteRpcClient.prototype.isForteHSASupport = false;
ForteRpcClient.prototype.isForteBFSupport = false;
ForteRpcClient.prototype.isForteFFPSupport = false;
ForteRpcClient.prototype.isForteVRSupport = false;
ForteRpcClient.prototype.isForteKSSSupport = false;
ForteRpcClient.prototype.isForteVESupport = false;
ForteRpcClient.prototype.isForteBYPASSSupport = false;
ForteRpcClient.prototype.isFortePrivateSupport = false;
ForteRpcClient.prototype.isForteSharedSupport = false;
ForteRpcClient.prototype.isForteEnvrionmentSupport = false;
ForteRpcClient.prototype.isFortePrivateVisible = false;
ForteRpcClient.prototype.isForteSharedVisible = false;
ForteRpcClient.prototype.isForteEnvrionmentVisible = false;
ForteRpcClient.prototype.isClassicLayout = false;
ForteRpcClient.prototype.tick = 100;
ForteRpcClient.prototype.errorCode = 0;

;// CONCATENATED MODULE: ./src/win32-winrt-shim/shell-injection/settings/human-rresence-detection-rpc-client.ts


var HumanPresenceDetectionRpcClient = /** @class */ (function () {
    function HumanPresenceDetectionRpcClient() {
        this.eventUsedCount = 0;
        this.onstatusupdated = null; // event EventHandler<string>
    }
    HumanPresenceDetectionRpcClient.createProxy = function () {
        return createVantageObjectProxy(HumanPresenceDetectionRpcClient, shimContext.vantageSyncAPI.HumanPresenceDetectionRpcClient, new Set(['onstatusupdated']), new Set(['getAllSetting']));
    };
    HumanPresenceDetectionRpcClient.prototype.registerCallback = function () {
        return this.eventUsedCount;
    };
    HumanPresenceDetectionRpcClient.prototype.unRegisterCallback = function () {
        return this.eventUsedCount;
    };
    HumanPresenceDetectionRpcClient.prototype.getAllSetting = function () {
        return JSON.stringify({
            capacity: '',
            capability: '',
            sensorType: 0,
            approachEnabled: false,
            approachDistance: 100,
            approachDistanceAutoAdjust: false,
            presenceLeaveEnabled: false,
            presenceLeaveWaitTime: 200,
            presenceLeaveCameraAssist: false,
            presenceLeaveDistance: 200,
            presenceLeaveDistanceAutoAdjust: false,
            videoAutoPauseResumeEnabled: false,
            faceIdRegistered: false,
            videoAutoPauseResumeVersion: '1.0.1',
            enabledYogaMode: false,
            errorCode: -1,
        });
    };
    HumanPresenceDetectionRpcClient.prototype.resetAllSetting = function () {
        var ret = 0;
        return ret;
    };
    HumanPresenceDetectionRpcClient.prototype.setApproachEnabled = function (enabled) {
        var ret = 0;
        return ret;
    };
    HumanPresenceDetectionRpcClient.prototype.setApproachDistance = function (distance) {
        var ret = 0;
        return ret;
    };
    HumanPresenceDetectionRpcClient.prototype.setApproachDistanceAutoAdjust = function (enabled) {
        var ret = 0;
        return ret;
    };
    HumanPresenceDetectionRpcClient.prototype.setPresenceLeaveEnabled = function (enabled) {
        var ret = 0;
        return ret;
    };
    HumanPresenceDetectionRpcClient.prototype.setPresenceLeaveWaitTime = function (waitTime) {
        var ret = 0;
        return ret;
    };
    HumanPresenceDetectionRpcClient.prototype.setPresenceLeaveCameraAssist = function (enabled) {
        var ret = 0;
        return ret;
    };
    HumanPresenceDetectionRpcClient.prototype.setPresenceLeaveDistance = function (distance) {
        var ret = 0;
        return ret;
    };
    HumanPresenceDetectionRpcClient.prototype.SetPresenceLeaveDistanceAutoAdjust = function (enabled) {
        var ret = 0;
        return ret;
    };
    HumanPresenceDetectionRpcClient.prototype.setVideoAutoPauseResume = function (enabled) {
        var ret = 0;
        return ret;
    };
    HumanPresenceDetectionRpcClient.prototype.setEnabledYogaMode = function (mode) {
        var ret = 0;
        return ret;
    };
    HumanPresenceDetectionRpcClient.prototype.reConnect = function () {
        // do nothing
    };
    return HumanPresenceDetectionRpcClient;
}());

HumanPresenceDetectionRpcClient.prototype.eventUsedCount = 0;
HumanPresenceDetectionRpcClient.prototype.onstatusupdated = null;

;// CONCATENATED MODULE: ./src/win32-winrt-shim/shell-injection/settings/power-client.ts


var PowerClient = /** @class */ (function () {
    function PowerClient() {
    }
    PowerClient.createProxy = function () {
        return createVantageObjectProxy(PowerClient, shimContext.vantageSyncAPI.PowerClient, null, null);
    };
    PowerClient.prototype.clientGetSmartStandbyCapability = function () {
        return shimContext.vantageSyncAPI.PowerClient.ClientGetSmartStandbyCapability();
    };
    PowerClient.prototype.clientGetSmartStandbyEnabled = function () {
        return {
            out_value: false,
            ret: -1,
        };
    };
    PowerClient.prototype.clientGetActiveStartEnd = function () {
        return {
            ret: -1,
            out_value: '09:00-18:00',
        };
    };
    PowerClient.prototype.clientGetDaysOfWeekOff = function () {
        return {
            ret: -1,
            out_value: '',
        };
    };
    PowerClient.prototype.clientSetSmartStandby = function (isEnabled) {
        return -1;
    };
    PowerClient.prototype.clientSetDaysOfWeekOff = function (weekOff) {
        return -1;
    };
    PowerClient.prototype.clientSetActiveStartEnd = function (timeStartEnd) {
        var ret = -1;
        return ret;
    };
    PowerClient.prototype.clientIsAutonomic = function () {
        return {
            out_value: false,
            ret: -1,
        };
    };
    PowerClient.prototype.clientSetAutonomic = function (isEnabled) {
        var ret = -1;
        return ret;
    };
    PowerClient.prototype.clientIsPresenceDataSufficient = function () {
        return {
            out_value: false,
            ret: -1,
        };
    };
    PowerClient.prototype.clientGetUserPresenceIntervals = function () {
        return {
            out_value: '',
            ret: -1,
        };
    };
    PowerClient.prototype.clientGetActiveHours = function () {
        return {
            out_value: '',
            ret: -1,
        };
    };
    PowerClient.prototype.clientGetServiceSpecVer = function () {
        return {
            out_value: 0,
            ret: -1,
        };
    };
    // Chargethreshold
    PowerClient.prototype.clientSetChargeThreshold = function (slotnum, startval, stopval) {
        return -1;
    };
    PowerClient.prototype.clientGetChargeThresholdInfo = function (slotnum) {
        return {
            iscapable: false,
            isenabled: false,
            startval: false,
            stopval: false,
            ret: -1,
        };
    };
    // EasyResume
    PowerClient.prototype.clientIsEasyResumeCapable = function () {
        return {
            out_value: 0,
            ret: -1,
        };
    };
    PowerClient.prototype.clientSetEasyResumeEnabled = function (IsEnabled) {
        return -1;
    };
    PowerClient.prototype.clientSetEasyResumeLockTimeout = function (timeout) {
        var ret = -1;
        return ret;
    };
    PowerClient.prototype.clientGetEasyResumeEnabled = function () {
        return {
            out_value: 0,
            ret: -1,
        };
    };
    PowerClient.prototype.clientGetEasyResumeLockTimeout = function () {
        return {
            out_value: 0,
            ret: -1,
        };
    };
    // Airplanemode
    PowerClient.prototype.clientIsAirplanePowerModeCapable = function () {
        return {
            out_value: 0,
            ret: -1,
        };
    };
    PowerClient.prototype.clientGetAirplanPowerMode = function () {
        return {
            out_value: false,
            ret: -1,
        };
    };
    PowerClient.prototype.clientGetAirplanPowerModeAutoDetection = function () {
        return {
            out_value: 0,
            ret: -1,
        };
    };
    PowerClient.prototype.clientSetAirplanePowerMode = function (retvalue) {
        var ret = -1;
        return ret;
    };
    PowerClient.prototype.clientSetAirplanePowerModeAutoDetection = function (retvalue) {
        var ret = -1;
        return ret;
    };
    // AlwaysOnUSB
    PowerClient.prototype.clientIsAlwaysOnUsbCapable = function () {
        return {
            out_value: false,
            ret: -1,
        };
    };
    PowerClient.prototype.clientGetAlwaysOnUSBValue = function () {
        return {
            out_value: false,
            ret: -1,
        };
    };
    PowerClient.prototype.clientSetAlwaysOnUSB = function (retvalue) {
        var ret = -1;
        return ret;
    };
    // Intelligent Cooling
    PowerClient.prototype.clientIsApsInformationCapable = function () {
        return {
            out_value: false,
            ret: -1,
        };
    };
    PowerClient.prototype.clientIsCoolModeCapable = function () {
        return {
            out_value: false,
            ret: -1,
        };
    };
    PowerClient.prototype.clientIsIntelligentCoolingCapable = function () {
        return {
            out_value: false,
            ret: -1,
        };
    };
    PowerClient.prototype.clientIsIntelligentCoolingAutoModeSupport = function () {
        return {
            out_value: false,
            ret: -1,
        };
    };
    PowerClient.prototype.clientIntelligentCoolingType = function () {
        return {
            out_value: false,
            ret: -1,
        };
    };
    PowerClient.prototype.clientSetCoolMode = function (retvalue) {
        var ret = -1;
        return ret;
    };
    PowerClient.prototype.clientSetIntelligentCooling = function (retvalue) {
        var ret = -1;
        return ret;
    };
    PowerClient.prototype.clientSetIntelligentCoolingAutoMode = function (retvalue) {
        var ret = -1;
        return ret;
    };
    PowerClient.prototype.clientGetCoolMode = function () {
        return {
            out_value: false,
            ret: -1,
        };
    };
    PowerClient.prototype.clientGetIntelligentCooling = function () {
        return {
            out_value: false,
            ret: -1,
        };
    };
    PowerClient.prototype.clientGetIntelligentCoolingAutoMode = function () {
        return {
            out_value: false,
            ret: -1,
        };
    };
    // Battery Functions
    PowerClient.prototype.clientGetFirmwareVersion = function (slotnum) {
        return {
            ret: -1,
            version: '',
        };
    };
    PowerClient.prototype.clientGetFullChargeCapacity = function (battnum) {
        return {
            out_value: -1,
            isCapable: false,
            ret: -1,
        };
    };
    PowerClient.prototype.clientGetDesignCapacity = function (battnum) {
        return {
            out_value: -1,
            isCapable: false,
            ret: -1,
        };
    };
    PowerClient.prototype.clientGetDesignVoltage = function (battnum) {
        return {
            out_value: -1,
            isCapable: false,
            ret: -1,
        };
    };
    PowerClient.prototype.clientGetSerialNumber = function (battnum) {
        return {
            out_value: -1,
            isCapable: false,
            ret: -1,
        };
    };
    PowerClient.prototype.clientGetAcAdapterWattage = function (battnum) {
        return {
            out_value: -1,
            isCapable: false,
            ret: -1,
        };
    };
    PowerClient.prototype.clientGetVoltage = function (battnum) {
        return {
            out_value: -1,
            isCapable: false,
            ret: -1,
        };
    };
    PowerClient.prototype.clientGetCurrent = function (battnum) {
        return {
            out_value: -1,
            isCapable: false,
            ret: -1,
        };
    };
    PowerClient.prototype.clientGetTemperature = function (battnum) {
        return {
            out_value: -1,
            isCapable: false,
            ret: -1,
        };
    };
    PowerClient.prototype.clientGetCycleCount = function (battnum) {
        return {
            out_value: -1,
            isCapable: false,
            ret: -1,
        };
    };
    PowerClient.prototype.clientGetRemainingPercentage = function (battnum) {
        return {
            out_value: -1,
            isCapable: false,
            ret: -1,
        };
    };
    PowerClient.prototype.clientGetRemainingCapacity = function (battnum) {
        return {
            out_value: -1,
            isCapable: false,
            ret: -1,
        };
    };
    PowerClient.prototype.clientGetRemainingTime = function (battnum) {
        return {
            out_value: -1,
            isCapable: false,
            ret: -1,
        };
    };
    PowerClient.prototype.clientGetChargeCompletionTime = function (battnum) {
        return {
            out_value: -1,
            isCapable: false,
            ret: -1,
        };
    };
    PowerClient.prototype.clientGetIsAcAttached = function (battnum) {
        return {
            out_value: -1,
            ret: -1,
        };
    };
    PowerClient.prototype.clientGetIsOnLowerThreshold = function (battnum) {
        return {
            out_value: -1,
            ret: -1,
        };
    };
    PowerClient.prototype.clientGetDeviceName = function (battnum) {
        return {
            out_value: -1,
            isCapable: false,
            ret: -1,
        };
    };
    PowerClient.prototype.clientGetBarCodeNumber = function (battnum) {
        return {
            out_value: -1,
            isCapable: false,
            ret: -1,
        };
    };
    PowerClient.prototype.clientGetManufacturerName = function (battnum) {
        return {
            out_value: -1,
            ret: -1,
        };
    };
    PowerClient.prototype.clientGetFirstUsedDate = function (battnum) {
        return {
            out_value: -1,
            isCapable: false,
            ret: -1,
        };
    };
    PowerClient.prototype.clientGetLastConditionDate = function (battnum) {
        return {
            out_value: '',
            ret: -1,
        };
    };
    PowerClient.prototype.clientGetManufactureDate = function (battnum) {
        return {
            out_value: '',
            ret: -1,
        };
    };
    PowerClient.prototype.clientGetChargeStatus = function (battnum) {
        return {
            out_value: 0,
            isCapable: false,
            ret: -1,
        };
    };
    PowerClient.prototype.clientGetDeviceChemistry = function (battnum) {
        return {
            out_value: 0,
            isCapable: false,
            ret: -1,
        };
    };
    PowerClient.prototype.clientGetCondition = function (battnum) {
        return {
            out_value: 0,
            ret: -1,
        };
    };
    PowerClient.prototype.clientGetControllerType = function (battnum) {
        return {
            out_value: 0,
            ret: -1,
        };
    };
    PowerClient.prototype.clientGetHealthStatus = function (battnum) {
        return {
            out_value: 0,
            isCapable: false,
            ret: -1,
        };
    };
    PowerClient.prototype.clientGetSpecificationInfo = function (battnum) {
        return { ret: -1, out_ver: 0, out_rev: 0, isCapable: false };
    };
    PowerClient.prototype.clientGetWarrantyInfo = function (battnum) {
        return {
            out_value: 0,
            ret: -1,
        };
    };
    PowerClient.prototype.clientGetSBSExData = function (battnum) {
        return {
            ACSourceInfoRet: 0,
            IsWarrantyValid: false,
            IsNonReplaceableBattery: false,
            ret: -1,
        };
    };
    PowerClient.prototype.updateSmartBatteryStatus = function (BatNum1Based) {
        var ret = -1;
        return ret;
    };
    PowerClient.prototype.clientQueryGaugeResetCapability = function (slotnum) {
        return {
            out_value: 0,
            ret: -1,
        };
    };
    PowerClient.prototype.clientStartBatteryGaugeReset = function (battnum) {
        var ret = -1;
        return ret;
    };
    PowerClient.prototype.clientStopBatteryGaugeReset = function (battnum) {
        var ret = -1;
        return ret;
    };
    PowerClient.prototype.clientGetReconditionState = function () {
        return {
            ret: -1,
            recond_battery: -1,
            recond_stage: -1,
            recond_stage_num: -1,
        };
    };
    PowerClient.prototype.clientGetResetResult = function (barcode) {
        return {
            ret: -1,
            errval: 0,
            tickhigh: 0,
            ticklow: 0,
        };
    };
    PowerClient.prototype.clientGetResetStartTime = function (barcode) {
        return {
            ret: -1,
            starthigh: 0,
            startlow: 0,
        };
    };
    PowerClient.prototype.clientGetFCCValue = function (barcode) {
        return {
            ret: -1,
            FCCbeforereset: 0,
            FCCafterreset: 0,
            desingCapa: 0,
        };
    };
    PowerClient.prototype.clientGetTemporaryChargeMode = function (battnum) {
        return { ret: -1, out_value: false };
    };
    PowerClient.prototype.clientGetDlsPiCapability = function (battnum) {
        return { ret: -1, out_value: false };
    };
    return PowerClient;
}());


;// CONCATENATED MODULE: ./src/win32-winrt-shim/shell-injection/settings/smart-notion-alert-rpc-client.ts


var SmartMotionAlertRpcClient = /** @class */ (function () {
    function SmartMotionAlertRpcClient() {
        this.eventUsedCount = 0;
        this.onstatusupdated = null; // event EventHandler<string>
    }
    SmartMotionAlertRpcClient.createProxy = function () {
        return createVantageObjectProxy(SmartMotionAlertRpcClient, shimContext.vantageSyncAPI.SmartMotionAlertRpcClient, new Set(['onstatusupdated']), new Set(['getMotionAlertSetting']));
    };
    SmartMotionAlertRpcClient.prototype.registerCallback = function () {
        return this.eventUsedCount;
    };
    SmartMotionAlertRpcClient.prototype.unRegisterCallback = function () {
        return this.eventUsedCount;
    };
    SmartMotionAlertRpcClient.prototype.getMotionAlertSetting = function () {
        return '';
    };
    SmartMotionAlertRpcClient.prototype.setMotionAlertEnabled = function (enabled) {
        var ret = 0;
        return ret;
    };
    SmartMotionAlertRpcClient.prototype.setMotionAlertCameraAllowed = function (allowed) {
        var ret = 0;
        return ret;
    };
    SmartMotionAlertRpcClient.prototype.setMotionAlertAlarmDuration = function (duration) {
        var ret = 0;
        return ret;
    };
    SmartMotionAlertRpcClient.prototype.setMotionAlertPhotoNumber = function (photoNumber) {
        var ret = 0;
        return ret;
    };
    SmartMotionAlertRpcClient.prototype.setMotionAlertPhotoAddress = function (address) {
        var ret = 0;
        return ret;
    };
    SmartMotionAlertRpcClient.prototype.reConnect = function () {
        // do nothing
    };
    return SmartMotionAlertRpcClient;
}());

SmartMotionAlertRpcClient.prototype.eventUsedCount = 0;
SmartMotionAlertRpcClient.prototype.onstatusupdated = null;

;// CONCATENATED MODULE: ./src/win32-winrt-shim/shell-injection/vantage-rpc.ts
var VantageRpcClientEx = /** @class */ (function () {
    function VantageRpcClientEx() {
    }
    VantageRpcClientEx.prototype.makeRequestAsync = function (request) {
        var _this = this;
        var _a;
        try {
            var win = window.top;
            this.rpcClient = win.chrome.webview.hostObjects.sync.vantageRpcClient.MakeRequestAsync(request, function (response) {
                var _a;
                (_a = _this.oncomplete) === null || _a === void 0 ? void 0 : _a.call(_this, response);
            }, function (response) {
                var _a;
                (_a = _this.onerror) === null || _a === void 0 ? void 0 : _a.call(_this, response);
            }, function (response) {
                var _a;
                (_a = _this.onprogress) === null || _a === void 0 ? void 0 : _a.call(_this, response);
            }).async();
        }
        catch (ex) {
            (_a = this.onerror) === null || _a === void 0 ? void 0 : _a.call(this, ex.message);
        }
    };
    VantageRpcClientEx.prototype.cancel = function () {
        var _a;
        (_a = this.rpcClient) === null || _a === void 0 ? void 0 : _a.Cancel();
    };
    return VantageRpcClientEx;
}());


;// CONCATENATED MODULE: ./src/win32-winrt-shim/shell-injection/vantage-stub.ts


var VantageStub = /** @class */ (function () {
    function VantageStub() {
        // use lamda to make refresh to be exclude from the prototype.
        this.refresh = function () {
            return shimContext.vantageSyncAPI.Shell.Refresh();
        };
        // deprecated
        // public navigateTime = 0;
        // public startNavigationTime = 0;
    }
    VantageStub.createProxy = function () {
        return createVantageObjectProxy(VantageStub, shimContext.vantageSyncAPI.startUpInfo, new Set(['onnetworkchanged']), null);
    };
    Object.defineProperty(VantageStub.prototype, "appStartTime", {
        get: function () {
            return shimContext.vantageSyncAPI.startUpInfo.appStartTime;
        },
        enumerable: false,
        configurable: true
    });
    Object.defineProperty(VantageStub.prototype, "navigationStartingTime", {
        get: function () {
            return shimContext.vantageSyncAPI.startUpInfo.navigationStartingTime;
        },
        enumerable: false,
        configurable: true
    });
    Object.defineProperty(VantageStub.prototype, "domloadedTime", {
        get: function () {
            return shimContext.vantageSyncAPI.startUpInfo.domloadedTime;
        },
        enumerable: false,
        configurable: true
    });
    Object.defineProperty(VantageStub.prototype, "certpinTime", {
        get: function () {
            return shimContext.vantageSyncAPI.startUpInfo.certpinTime;
        },
        enumerable: false,
        configurable: true
    });
    Object.defineProperty(VantageStub.prototype, "launchParms", {
        get: function () {
            return shimContext.vantageSyncAPI.startUpInfo.launchParms;
        },
        enumerable: false,
        configurable: true
    });
    Object.defineProperty(VantageStub.prototype, "launchType", {
        get: function () {
            return shimContext.vantageSyncAPI.startUpInfo.launchType;
        },
        enumerable: false,
        configurable: true
    });
    Object.defineProperty(VantageStub.prototype, "toastMsgName", {
        get: function () {
            return shimContext.vantageSyncAPI.startUpInfo.toastMsgName;
        },
        enumerable: false,
        configurable: true
    });
    return VantageStub;
}());


;// CONCATENATED MODULE: ./src/win32-winrt-shim/shell-injection/webview.ts
var __extends = (undefined && undefined.__extends) || (function () {
    var extendStatics = function (d, b) {
        extendStatics = Object.setPrototypeOf ||
            ({ __proto__: [] } instanceof Array && function (d, b) { d.__proto__ = b; }) ||
            function (d, b) { for (var p in b) if (Object.prototype.hasOwnProperty.call(b, p)) d[p] = b[p]; };
        return extendStatics(d, b);
    };
    return function (d, b) {
        if (typeof b !== "function" && b !== null)
            throw new TypeError("Class extends value " + String(b) + " is not a constructor or null");
        extendStatics(d, b);
        function __() { this.constructor = d; }
        d.prototype = b === null ? Object.create(b) : (__.prototype = b.prototype, new __());
    };
})();
var webview_awaiter = (undefined && undefined.__awaiter) || function (thisArg, _arguments, P, generator) {
    function adopt(value) { return value instanceof P ? value : new P(function (resolve) { resolve(value); }); }
    return new (P || (P = Promise))(function (resolve, reject) {
        function fulfilled(value) { try { step(generator.next(value)); } catch (e) { reject(e); } }
        function rejected(value) { try { step(generator["throw"](value)); } catch (e) { reject(e); } }
        function step(result) { result.done ? resolve(result.value) : adopt(result.value).then(fulfilled, rejected); }
        step((generator = generator.apply(thisArg, _arguments || [])).next());
    });
};
var webview_generator = (undefined && undefined.__generator) || function (thisArg, body) {
    var _ = { label: 0, sent: function() { if (t[0] & 1) throw t[1]; return t[1]; }, trys: [], ops: [] }, f, y, t, g;
    return g = { next: verb(0), "throw": verb(1), "return": verb(2) }, typeof Symbol === "function" && (g[Symbol.iterator] = function() { return this; }), g;
    function verb(n) { return function (v) { return step([n, v]); }; }
    function step(op) {
        if (f) throw new TypeError("Generator is already executing.");
        while (_) try {
            if (f = 1, y && (t = op[0] & 2 ? y["return"] : op[0] ? y["throw"] || ((t = y["return"]) && t.call(y), 0) : y.next) && !(t = t.call(y, op[1])).done) return t;
            if (y = 0, t) op = [op[0] & 2, t.value];
            switch (op[0]) {
                case 0: case 1: t = op; break;
                case 4: _.label++; return { value: op[1], done: false };
                case 5: _.label++; y = op[1]; op = [0]; continue;
                case 7: op = _.ops.pop(); _.trys.pop(); continue;
                default:
                    if (!(t = _.trys, t = t.length > 0 && t[t.length - 1]) && (op[0] === 6 || op[0] === 2)) { _ = 0; continue; }
                    if (op[0] === 3 && (!t || (op[1] > t[0] && op[1] < t[3]))) { _.label = op[1]; break; }
                    if (op[0] === 6 && _.label < t[1]) { _.label = t[1]; t = op; break; }
                    if (t && _.label < t[2]) { _.label = t[2]; _.ops.push(op); break; }
                    if (t[2]) _.ops.pop();
                    _.trys.pop(); continue;
            }
            op = body.call(thisArg, _);
        } catch (e) { op = [6, e]; y = 0; } finally { f = t = 0; }
        if (op[0] & 5) throw op[1]; return { value: op[0] ? op[1] : void 0, done: true };
    }
};



var MsWebviewHelper = /** @class */ (function () {
    function MsWebviewHelper() {
    }
    Object.defineProperty(MsWebviewHelper.prototype, "isInOfflineMode", {
        // public static string Locale => LocaleAgent.GetLocale();
        get: function () {
            return shimContext.vantageSyncAPI.Shell.IsInOfflineMode;
        },
        enumerable: false,
        configurable: true
    });
    MsWebviewHelper.getInstance = function () {
        return MsWebviewHelper._instance;
    };
    MsWebviewHelper.prototype.notifyServiceWorkerReady = function (isReady) {
        shimContext.vantageSyncAPI.Shell.NotifyServiceWorkerReady(isReady);
    };
    MsWebviewHelper._instance = new MsWebviewHelper();
    return MsWebviewHelper;
}());

;// CONCATENATED MODULE: ./src/win32-winrt-shim/types/vantage-winrt-interface.ts
var PowerSupplyStatus;
(function (PowerSupplyStatus) {
    PowerSupplyStatus[PowerSupplyStatus["notPresent"] = 0] = "notPresent";
})(PowerSupplyStatus || (PowerSupplyStatus = {}));
var GeolocationAccessStatus;
(function (GeolocationAccessStatus) {
    GeolocationAccessStatus[GeolocationAccessStatus["allowed"] = 1] = "allowed";
    GeolocationAccessStatus[GeolocationAccessStatus["denied"] = 2] = "denied";
    GeolocationAccessStatus[GeolocationAccessStatus["unspecified"] = 0] = "unspecified";
})(GeolocationAccessStatus || (GeolocationAccessStatus = {}));
var LaunchQuerySupportStatus;
(function (LaunchQuerySupportStatus) {
    LaunchQuerySupportStatus[LaunchQuerySupportStatus["AppNotInstalled"] = 1] = "AppNotInstalled";
    LaunchQuerySupportStatus[LaunchQuerySupportStatus["AppUnavailable"] = 2] = "AppUnavailable";
    LaunchQuerySupportStatus[LaunchQuerySupportStatus["Available"] = 0] = "Available";
    LaunchQuerySupportStatus[LaunchQuerySupportStatus["NotSupported"] = 3] = "NotSupported";
    LaunchQuerySupportStatus[LaunchQuerySupportStatus["Unknown"] = 4] = "Unknown";
})(LaunchQuerySupportStatus || (LaunchQuerySupportStatus = {}));
var LaunchQuerySupportType;
(function (LaunchQuerySupportType) {
    LaunchQuerySupportType[LaunchQuerySupportType["Uri"] = 0] = "Uri";
    LaunchQuerySupportType[LaunchQuerySupportType["UriForResults"] = 1] = "UriForResults";
})(LaunchQuerySupportType || (LaunchQuerySupportType = {}));
var ProcessorArchitecture;
(function (ProcessorArchitecture) {
    ProcessorArchitecture[ProcessorArchitecture["arm"] = 5] = "arm";
    ProcessorArchitecture[ProcessorArchitecture["neutral"] = 11] = "neutral";
    ProcessorArchitecture[ProcessorArchitecture["unknown"] = 65535] = "unknown";
    ProcessorArchitecture[ProcessorArchitecture["x64"] = 9] = "x64";
    ProcessorArchitecture[ProcessorArchitecture["x86"] = 0] = "x86";
})(ProcessorArchitecture || (ProcessorArchitecture = {}));
var BinaryStringEncoding;
(function (BinaryStringEncoding) {
    BinaryStringEncoding["Utf8"] = "Utf8";
})(BinaryStringEncoding || (BinaryStringEncoding = {}));

;// CONCATENATED MODULE: ./src/win32-winrt-shim/winrt-injection/Device.ts
var Device_extends = (undefined && undefined.__extends) || (function () {
    var extendStatics = function (d, b) {
        extendStatics = Object.setPrototypeOf ||
            ({ __proto__: [] } instanceof Array && function (d, b) { d.__proto__ = b; }) ||
            function (d, b) { for (var p in b) if (Object.prototype.hasOwnProperty.call(b, p)) d[p] = b[p]; };
        return extendStatics(d, b);
    };
    return function (d, b) {
        if (typeof b !== "function" && b !== null)
            throw new TypeError("Class extends value " + String(b) + " is not a constructor or null");
        extendStatics(d, b);
        function __() { this.constructor = d; }
        d.prototype = b === null ? Object.create(b) : (__.prototype = b.prototype, new __());
    };
})();
var Device_awaiter = (undefined && undefined.__awaiter) || function (thisArg, _arguments, P, generator) {
    function adopt(value) { return value instanceof P ? value : new P(function (resolve) { resolve(value); }); }
    return new (P || (P = Promise))(function (resolve, reject) {
        function fulfilled(value) { try { step(generator.next(value)); } catch (e) { reject(e); } }
        function rejected(value) { try { step(generator["throw"](value)); } catch (e) { reject(e); } }
        function step(result) { result.done ? resolve(result.value) : adopt(result.value).then(fulfilled, rejected); }
        step((generator = generator.apply(thisArg, _arguments || [])).next());
    });
};
var Device_generator = (undefined && undefined.__generator) || function (thisArg, body) {
    var _ = { label: 0, sent: function() { if (t[0] & 1) throw t[1]; return t[1]; }, trys: [], ops: [] }, f, y, t, g;
    return g = { next: verb(0), "throw": verb(1), "return": verb(2) }, typeof Symbol === "function" && (g[Symbol.iterator] = function() { return this; }), g;
    function verb(n) { return function (v) { return step([n, v]); }; }
    function step(op) {
        if (f) throw new TypeError("Generator is already executing.");
        while (_) try {
            if (f = 1, y && (t = op[0] & 2 ? y["return"] : op[0] ? y["throw"] || ((t = y["return"]) && t.call(y), 0) : y.next) && !(t = t.call(y, op[1])).done) return t;
            if (y = 0, t) op = [op[0] & 2, t.value];
            switch (op[0]) {
                case 0: case 1: t = op; break;
                case 4: _.label++; return { value: op[1], done: false };
                case 5: _.label++; y = op[1]; op = [0]; continue;
                case 7: op = _.ops.pop(); _.trys.pop(); continue;
                default:
                    if (!(t = _.trys, t = t.length > 0 && t[t.length - 1]) && (op[0] === 6 || op[0] === 2)) { _ = 0; continue; }
                    if (op[0] === 3 && (!t || (op[1] > t[0] && op[1] < t[3]))) { _.label = op[1]; break; }
                    if (op[0] === 6 && _.label < t[1]) { _.label = t[1]; t = op; break; }
                    if (t && _.label < t[2]) { _.label = t[2]; _.ops.push(op); break; }
                    if (t[2]) _.ops.pop();
                    _.trys.pop(); continue;
            }
            op = body.call(thisArg, _);
        } catch (e) { op = [6, e]; y = 0; } finally { f = t = 0; }
        if (op[0] & 5) throw op[1]; return { value: op[0] ? op[1] : void 0, done: true };
    }
};




var BatteryInfo = /** @class */ (function () {
    function BatteryInfo(report) {
        this.report = report;
    }
    BatteryInfo.prototype.getReport = function () {
        if (!this.report) {
            return null;
        }
        return Object.assign({}, this.report);
    };
    return BatteryInfo;
}());

var DeviceSelector = /** @class */ (function () {
    function DeviceSelector(aqsFilter) {
        this.aqsFilter = aqsFilter;
    }
    return DeviceSelector;
}());

var Geolocator = /** @class */ (function (_super) {
    Device_extends(Geolocator, _super);
    function Geolocator() {
        return _super.call(this, shimContext.vantageAsyncAPI.GeoLocator, null) || this;
    }
    Geolocator.requestAccessAsync = function () {
        return promisize(shimContext.vantageAsyncAPI.GeoLocator.RequestAccessAsync, []);
    };
    return Geolocator;
}(VantageEventListener));

var GeographicRegion = /** @class */ (function () {
    function GeographicRegion() {
    }
    Object.defineProperty(GeographicRegion.prototype, "codeTwoLetter", {
        get: function () {
            return shimContext.vantageSyncAPI.Shell.RegionCodeTwoLetter;
        },
        enumerable: false,
        configurable: true
    });
    return GeographicRegion;
}());

var Globalization = /** @class */ (function () {
    function Globalization() {
        this.GeographicRegion = GeographicRegion;
        this.DateTimeFormatting = {
            DateTimeFormatter: function (formatName) {
                return shimContext.vantageSyncAPI.Misc.GetDateTimeFormater(formatName);
            },
        };
    }
    return Globalization;
}());

var PowerManager = /** @class */ (function (_super) {
    Device_extends(PowerManager, _super);
    function PowerManager() {
        return _super.call(this, shimContext === null || shimContext === void 0 ? void 0 : shimContext.vantageSyncAPI.PowerManager, null) || this;
    }
    Object.defineProperty(PowerManager.prototype, "remainingChargePercent", {
        get: function () {
            return shimContext.vantageSyncAPI.PowerManager.RemainingChargePercent;
        },
        enumerable: false,
        configurable: true
    });
    Object.defineProperty(PowerManager.prototype, "remainingDischargeTime", {
        get: function () {
            return shimContext.vantageSyncAPI.PowerManager.RemainingDischargeTime;
        },
        enumerable: false,
        configurable: true
    });
    Object.defineProperty(PowerManager.prototype, "batteryStatus", {
        get: function () {
            return shimContext.vantageSyncAPI.PowerManager.BatteryStatus;
        },
        enumerable: false,
        configurable: true
    });
    Object.defineProperty(PowerManager.prototype, "powerSupplyStatus", {
        get: function () {
            return shimContext.vantageSyncAPI.PowerManager.PowerSupplyStatus;
        },
        enumerable: false,
        configurable: true
    });
    return PowerManager;
}(VantageEventListener));

var Power = /** @class */ (function () {
    function Power() {
        this.powerManager = new PowerManager();
        this.Battery = new (/** @class */ (function () {
            function class_1() {
            }
            class_1.prototype.getDeviceSelector = function () {
                return shimContext.vantageSyncAPI.PowerManager.GetBatterySelector();
            };
            class_1.prototype.fromIdAsync = function (id) {
                return Device_awaiter(this, void 0, void 0, function () {
                    var result, batteryInfo;
                    return Device_generator(this, function (_a) {
                        switch (_a.label) {
                            case 0: return [4 /*yield*/, promisize(shimContext.vantageAsyncAPI.DeviceManager.BatteryFromIdAsync, [id])];
                            case 1:
                                result = _a.sent();
                                batteryInfo = safeJsonParse(result);
                                if (!batteryInfo) {
                                    return [2 /*return*/, null];
                                }
                                return [2 /*return*/, new BatteryInfo({
                                        chargeRateInMilliwatts: batteryInfo.ChargeRateInMilliwatts,
                                        designCapacityInMilliwattHours: batteryInfo.DesignCapacityInMilliwattHours,
                                        fullChargeCapacityInMilliwattHours: batteryInfo.FullChargeCapacityInMilliwattHours,
                                        remainingCapacityInMilliwattHours: batteryInfo.RemainingCapacityInMilliwattHours,
                                        status: batteryInfo.Status,
                                    })];
                        }
                    });
                });
            };
            return class_1;
        }()))();
        this.PowerSupplyStatus = PowerSupplyStatus;
    }
    Object.defineProperty(Power.prototype, "PowerManager", {
        get: function () {
            return this.powerManager;
        },
        enumerable: false,
        configurable: true
    });
    return Power;
}());

var DeviceInfo = /** @class */ (function () {
    function DeviceInfo() {
        this.id = '';
        this.enclosureLocation = {
            panel: '',
        };
    }
    return DeviceInfo;
}());

var PnpObject = /** @class */ (function () {
    function PnpObject() {
        this.properties = {
            manufacturerName: '',
            modelName: '',
            modelNumber: '',
        };
    }
    return PnpObject;
}());

var Device = /** @class */ (function (_super) {
    Device_extends(Device, _super);
    function Device(deviceProxy) {
        return _super.call(this, deviceProxy, null) || this;
    }
    return Device;
}(VantageEventListener));

var DeviceInformation = /** @class */ (function () {
    function DeviceInformation() {
    }
    DeviceInformation.prototype.findAllAsync = function (deviceSelector, additionalProperties) {
        return Device_awaiter(this, void 0, void 0, function () {
            var retVal;
            return Device_generator(this, function (_a) {
                switch (_a.label) {
                    case 0:
                        if (!(typeof deviceSelector == 'number')) return [3 /*break*/, 2];
                        return [4 /*yield*/, promisize(shimContext.vantageAsyncAPI.DeviceManager.FindAllByDeviceClassAsync, [deviceSelector])];
                    case 1:
                        retVal = _a.sent();
                        return [3 /*break*/, 4];
                    case 2:
                        if (!(typeof deviceSelector === 'string')) return [3 /*break*/, 4];
                        return [4 /*yield*/, promisize(shimContext.vantageAsyncAPI.DeviceManager.FindAllBySelectorAsync, [deviceSelector, additionalProperties])];
                    case 3:
                        retVal = _a.sent();
                        _a.label = 4;
                    case 4:
                        if (!retVal) {
                            return [2 /*return*/, null];
                        }
                        return [2 /*return*/, new Proxy(safeJsonParse(retVal), {
                                get: function (devices, propIndex) {
                                    if (propIndex === 'getAt') {
                                        return function (idx) { return devices[idx]; };
                                    }
                                    return devices[propIndex];
                                },
                            })];
                }
            });
        });
    };
    return DeviceInformation;
}());
var Pnp = /** @class */ (function () {
    function Pnp() {
        this.PnpObject = new (/** @class */ (function () {
            function class_2() {
            }
            class_2.prototype.createFromIdAsync = function (pnpObjectType, id, properties) {
                return Device_awaiter(this, void 0, void 0, function () {
                    var infoText, info;
                    return Device_generator(this, function (_a) {
                        switch (_a.label) {
                            case 0: return [4 /*yield*/, promisize(shimContext.vantageAsyncAPI.DeviceManager.CreatePnpObjectFromIdAsync, [
                                    pnpObjectType,
                                    id,
                                    properties && properties.length > 0 ? JSON.stringify(properties) : null,
                                ])];
                            case 1:
                                infoText = _a.sent();
                                info = safeJsonParse(infoText);
                                if (!info) {
                                    return [2 /*return*/, null];
                                }
                                return [2 /*return*/, {
                                        id: info.Id,
                                        type: info.Type,
                                        properties: info.Properties,
                                    }];
                        }
                    });
                });
            };
            return class_2;
        }()))();
    }
    return Pnp;
}());
var DeviceAccessInformation = /** @class */ (function () {
    function DeviceAccessInformation() {
    }
    DeviceAccessInformation.prototype.createFromDeviceClass = function (deviceClass) {
        var deviceProxy = shimContext.vantageSyncAPI.DeviceManager.CreateFromDeviceClass(deviceClass);
        if (deviceProxy) {
            return new Device(deviceProxy);
        }
        return null;
    };
    return DeviceAccessInformation;
}());
var Devices = /** @class */ (function () {
    function Devices() {
        this.Enumeration = {
            DeviceClass: Object.freeze({
                // all: 0;
                audioCapture: 1,
                // audioRender: 2;
                // imageScanner: 5;
                // location: 6;
                // portableStorageDevice: 4;
                videoCapture: 4,
            }),
            Panel: Object.freeze({
                unknown: 0,
                front: 1,
                back: 2,
                top: 3,
                bottom: 4,
                left: 5,
                right: 6,
            }),
            DeviceAccessInformation: new DeviceAccessInformation(),
            DeviceInformation: new DeviceInformation(),
            Pnp: new Pnp(),
        };
        this.Geolocation = {
            Geolocator: Geolocator,
            GeolocationAccessStatus: GeolocationAccessStatus,
        };
        this.Power = new Power();
    }
    return Devices;
}());


;// CONCATENATED MODULE: ./src/win32-winrt-shim/winrt-injection/http.ts
var http_awaiter = (undefined && undefined.__awaiter) || function (thisArg, _arguments, P, generator) {
    function adopt(value) { return value instanceof P ? value : new P(function (resolve) { resolve(value); }); }
    return new (P || (P = Promise))(function (resolve, reject) {
        function fulfilled(value) { try { step(generator.next(value)); } catch (e) { reject(e); } }
        function rejected(value) { try { step(generator["throw"](value)); } catch (e) { reject(e); } }
        function step(result) { result.done ? resolve(result.value) : adopt(result.value).then(fulfilled, rejected); }
        step((generator = generator.apply(thisArg, _arguments || [])).next());
    });
};
var http_generator = (undefined && undefined.__generator) || function (thisArg, body) {
    var _ = { label: 0, sent: function() { if (t[0] & 1) throw t[1]; return t[1]; }, trys: [], ops: [] }, f, y, t, g;
    return g = { next: verb(0), "throw": verb(1), "return": verb(2) }, typeof Symbol === "function" && (g[Symbol.iterator] = function() { return this; }), g;
    function verb(n) { return function (v) { return step([n, v]); }; }
    function step(op) {
        if (f) throw new TypeError("Generator is already executing.");
        while (_) try {
            if (f = 1, y && (t = op[0] & 2 ? y["return"] : op[0] ? y["throw"] || ((t = y["return"]) && t.call(y), 0) : y.next) && !(t = t.call(y, op[1])).done) return t;
            if (y = 0, t) op = [op[0] & 2, t.value];
            switch (op[0]) {
                case 0: case 1: t = op; break;
                case 4: _.label++; return { value: op[1], done: false };
                case 5: _.label++; y = op[1]; op = [0]; continue;
                case 7: op = _.ops.pop(); _.trys.pop(); continue;
                default:
                    if (!(t = _.trys, t = t.length > 0 && t[t.length - 1]) && (op[0] === 6 || op[0] === 2)) { _ = 0; continue; }
                    if (op[0] === 3 && (!t || (op[1] > t[0] && op[1] < t[3]))) { _.label = op[1]; break; }
                    if (op[0] === 6 && _.label < t[1]) { _.label = t[1]; t = op; break; }
                    if (t && _.label < t[2]) { _.label = t[2]; _.ops.push(op); break; }
                    if (t[2]) _.ops.pop();
                    _.trys.pop(); continue;
            }
            op = body.call(thisArg, _);
        } catch (e) { op = [6, e]; y = 0; } finally { f = t = 0; }
        if (op[0] & 5) throw op[1]; return { value: op[0] ? op[1] : void 0, done: true };
    }
};


var Cookie = /** @class */ (function () {
    function Cookie() {
        this.name = '';
        this.value = '';
        this.domain = '';
        this.path = '';
    }
    return Cookie;
}());

var HttpBaseProtocolFilter = /** @class */ (function () {
    function HttpBaseProtocolFilter() {
        this.cookieManager = {
            // getCookies: async (uri: Van.IUri) => {
            //   const result = await promisize<string>(shimContext.vantageAsyncAPI.CookieManager.GetCookiesAsync, [
            //     uri.url,
            //   ]);
            //   return safeJsonParse(result) as Van.ICookie[];
            // },
            getCookies: function (uri) {
                // const retVal: string = shimContext.vantageSyncAPI.CookieManager.GetCookies(uri.url);
                // return safeJsonParse(retVal) as Van.ICookie[];
                return [];
            },
            deleteCookie: function (cookie) {
                shimContext.vantageSyncAPI.CookieManager.DeleteCookies(JSON.stringify(cookie));
            },
        };
    }
    return HttpBaseProtocolFilter;
}());

var FakeBuffer = /** @class */ (function () {
    function FakeBuffer() {
        this.length = 0;
        this.content = '';
    }
    return FakeBuffer;
}());

var HttpResponse = /** @class */ (function () {
    function HttpResponse(response) {
        var _this = this;
        this.statusCode = 0;
        this.response = response;
        this.statusCode = response === null || response === void 0 ? void 0 : response.statusCode;
        this.content = {
            readAsStringAsync: function () {
                var _a;
                return (_a = _this.response) === null || _a === void 0 ? void 0 : _a.content;
            },
            readAsBufferAsync: function () {
                var _a, _b;
                return {
                    length: (_a = _this.response) === null || _a === void 0 ? void 0 : _a.content.length,
                    content: (_b = _this.response) === null || _b === void 0 ? void 0 : _b.content,
                };
            },
        };
    }
    return HttpResponse;
}());

var RequestHeader = /** @class */ (function () {
    function RequestHeader() {
        this.keyMap = {};
    }
    RequestHeader.prototype.getData = function () {
        return Object.assign({}, this.keyMap);
    };
    RequestHeader.prototype.append = function (key, value) {
        this.keyMap[key] = value;
    };
    return RequestHeader;
}());

var HttpStringContent = /** @class */ (function () {
    function HttpStringContent(postData, unicodeEncoding, contentType) {
        this.data = postData;
        this.unicodeEncoding = unicodeEncoding;
        this.contentType = contentType;
    }
    return HttpStringContent;
}());

var HttpRequestMessage = /** @class */ (function () {
    function HttpRequestMessage(httpMethod, uri) {
        this.headers = new RequestHeader();
        this.httpMethod = httpMethod;
        this.uri = uri;
    }
    return HttpRequestMessage;
}());

var HttpFormUrlEncodedContent = /** @class */ (function () {
    function HttpFormUrlEncodedContent(mapData) {
        this.mapData = mapData;
    }
    HttpFormUrlEncodedContent.prototype.toString = function () {
        var data = this.mapData.getData();
        var resultList = [];
        data.forEach(function (value, key) {
            resultList.push("".concat(encodeURIComponent(key), "=").concat(encodeURIComponent(value)));
        });
        return resultList.join('&');
    };
    return HttpFormUrlEncodedContent;
}());

var HttpClient = /** @class */ (function () {
    function HttpClient() {
    }
    HttpClient.prototype.sendRequestAsync = function (requestParam) {
        var _a;
        return http_awaiter(this, void 0, void 0, function () {
            var request, response;
            return http_generator(this, function (_b) {
                switch (_b.label) {
                    case 0:
                        if (((_a = requestParam.httpMethod) === null || _a === void 0 ? void 0 : _a.toLowerCase()) === 'get') {
                            request = promisize(shimContext.vantageAsyncAPI.HttpClient.SendGetRequestAsStringAsync, [requestParam.uri.url, JSON.stringify(requestParam.headers.getData())]);
                        }
                        else {
                            request = promisize(shimContext.vantageAsyncAPI.HttpClient.SendPostStringRequestAsync, [
                                requestParam.uri.url,
                                JSON.stringify(requestParam.headers.getData()),
                                JSON.stringify(requestParam.content),
                            ]);
                        }
                        return [4 /*yield*/, request];
                    case 1:
                        response = _b.sent();
                        return [2 /*return*/, new HttpResponse(safeJsonParse(response))];
                }
            });
        });
    };
    HttpClient.prototype.close = function () {
        // do nothing
    };
    return HttpClient;
}());

var Web = /** @class */ (function () {
    function Web() {
        this.Http = {
            HttpRequestMessage: HttpRequestMessage,
            HttpMethod: Object.freeze({
                get: 'get',
                post: 'post',
                put: 'put',
                delete: 'delete',
            }),
            HttpClient: HttpClient,
            HttpFormUrlEncodedContent: HttpFormUrlEncodedContent,
            Filters: {
                HttpBaseProtocolFilter: HttpBaseProtocolFilter,
            },
            HttpStringContent: HttpStringContent,
        };
    }
    return Web;
}());

var Uri = /** @class */ (function () {
    function Uri(uri) {
        var url = new URL(uri);
        this.url = uri;
        this.host = url.host;
        this.path = url.pathname;
    }
    return Uri;
}());

var StringMap = /** @class */ (function () {
    function StringMap() {
        this.map = new Map();
    }
    StringMap.prototype.insert = function (key, value) {
        this.map.set(key, value);
    };
    StringMap.prototype.getData = function () {
        return this.map;
    };
    return StringMap;
}());

var Foundation = /** @class */ (function () {
    function Foundation() {
        this.Uri = Uri;
        this.Collections = {
            StringMap: StringMap,
        };
    }
    return Foundation;
}());


;// CONCATENATED MODULE: ./src/win32-winrt-shim/winrt-injection/media-capablity.ts
var media_capablity_extends = (undefined && undefined.__extends) || (function () {
    var extendStatics = function (d, b) {
        extendStatics = Object.setPrototypeOf ||
            ({ __proto__: [] } instanceof Array && function (d, b) { d.__proto__ = b; }) ||
            function (d, b) { for (var p in b) if (Object.prototype.hasOwnProperty.call(b, p)) d[p] = b[p]; };
        return extendStatics(d, b);
    };
    return function (d, b) {
        if (typeof b !== "function" && b !== null)
            throw new TypeError("Class extends value " + String(b) + " is not a constructor or null");
        extendStatics(d, b);
        function __() { this.constructor = d; }
        d.prototype = b === null ? Object.create(b) : (__.prototype = b.prototype, new __());
    };
})();
var media_capablity_awaiter = (undefined && undefined.__awaiter) || function (thisArg, _arguments, P, generator) {
    function adopt(value) { return value instanceof P ? value : new P(function (resolve) { resolve(value); }); }
    return new (P || (P = Promise))(function (resolve, reject) {
        function fulfilled(value) { try { step(generator.next(value)); } catch (e) { reject(e); } }
        function rejected(value) { try { step(generator["throw"](value)); } catch (e) { reject(e); } }
        function step(result) { result.done ? resolve(result.value) : adopt(result.value).then(fulfilled, rejected); }
        step((generator = generator.apply(thisArg, _arguments || [])).next());
    });
};
var media_capablity_generator = (undefined && undefined.__generator) || function (thisArg, body) {
    var _ = { label: 0, sent: function() { if (t[0] & 1) throw t[1]; return t[1]; }, trys: [], ops: [] }, f, y, t, g;
    return g = { next: verb(0), "throw": verb(1), "return": verb(2) }, typeof Symbol === "function" && (g[Symbol.iterator] = function() { return this; }), g;
    function verb(n) { return function (v) { return step([n, v]); }; }
    function step(op) {
        if (f) throw new TypeError("Generator is already executing.");
        while (_) try {
            if (f = 1, y && (t = op[0] & 2 ? y["return"] : op[0] ? y["throw"] || ((t = y["return"]) && t.call(y), 0) : y.next) && !(t = t.call(y, op[1])).done) return t;
            if (y = 0, t) op = [op[0] & 2, t.value];
            switch (op[0]) {
                case 0: case 1: t = op; break;
                case 4: _.label++; return { value: op[1], done: false };
                case 5: _.label++; y = op[1]; op = [0]; continue;
                case 7: op = _.ops.pop(); _.trys.pop(); continue;
                default:
                    if (!(t = _.trys, t = t.length > 0 && t[t.length - 1]) && (op[0] === 6 || op[0] === 2)) { _ = 0; continue; }
                    if (op[0] === 3 && (!t || (op[1] > t[0] && op[1] < t[3]))) { _.label = op[1]; break; }
                    if (op[0] === 6 && _.label < t[1]) { _.label = t[1]; t = op; break; }
                    if (t && _.label < t[2]) { _.label = t[2]; _.ops.push(op); break; }
                    if (t[2]) _.ops.pop();
                    _.trys.pop(); continue;
            }
            op = body.call(thisArg, _);
        } catch (e) { op = [6, e]; y = 0; } finally { f = t = 0; }
        if (op[0] & 5) throw op[1]; return { value: op[0] ? op[1] : void 0, done: true };
    }
};



var MediaCaptureInitializationSettings = /** @class */ (function () {
    function MediaCaptureInitializationSettings() {
        this.audioDeviceId = '';
        this.videoDeviceId = '';
        this.streamingCaptureMode = 1; // Windows.Media.Capture.StreamingCaptureMode.audio;
        this.photoCaptureSource = 0; // Windows.Media.Capture.PhotoCaptureSource.auto;
    }
    return MediaCaptureInitializationSettings;
}());

var MediaCapablities = /** @class */ (function () {
    function MediaCapablities(mediaCapture, propertyName) {
        this.mediaCapture = mediaCapture;
        this.propertyName = propertyName;
    }
    Object.defineProperty(MediaCapablities.prototype, "capabilitiesProxy", {
        get: function () {
            switch (this.propertyName) {
                case 'brightness':
                    return this.mediaCapture.VideoDeviceController.brightness;
                case 'contrast':
                    return this.mediaCapture.VideoDeviceController.contrast;
                case 'exposure':
                    return this.mediaCapture.VideoDeviceController.exposure;
                case 'focus':
                    return this.mediaCapture.VideoDeviceController.focus;
            }
        },
        enumerable: false,
        configurable: true
    });
    Object.defineProperty(MediaCapablities.prototype, "capabilities", {
        get: function () {
            return this.capabilitiesProxy.capabilities;
        },
        enumerable: false,
        configurable: true
    });
    MediaCapablities.prototype.trySetValue = function (newVal) {
        this.capabilitiesProxy.TrySetValue(newVal);
    };
    MediaCapablities.prototype.tryGetValue = function () {
        return safeJsonParse(this.mediaCapture.TryGetVideoValue(this.propertyName));
    };
    MediaCapablities.prototype.trySetAuto = function (newVal) {
        return this.capabilitiesProxy.TrySetAuto(newVal);
    };
    MediaCapablities.prototype.tryGetAuto = function () {
        return safeJsonParse(this.mediaCapture.TryGetVideoAuto(this.propertyName));
    };
    return MediaCapablities;
}());

var AudioDeviceController = /** @class */ (function () {
    function AudioDeviceController(mediaCapture) {
        this.mediaCapture = mediaCapture;
    }
    Object.defineProperty(AudioDeviceController.prototype, "volumePercent", {
        get: function () {
            return this.mediaCapture.AudioDeviceController.VolumePercent;
        },
        set: function (val) {
            this.mediaCapture.AudioDeviceController.VolumePercent = val;
        },
        enumerable: false,
        configurable: true
    });
    Object.defineProperty(AudioDeviceController.prototype, "muted", {
        get: function () {
            return this.mediaCapture.AudioDeviceController.Muted;
        },
        set: function (val) {
            this.mediaCapture.AudioDeviceController.Muted = val;
        },
        enumerable: false,
        configurable: true
    });
    AudioDeviceController.prototype.getAvailableMediaStreamProperties = function (mediaType) {
        return safeJsonParse(this.mediaCapture.GetAvailableAudioStreamProperties(mediaType));
    };
    AudioDeviceController.prototype.getMediaStreamProperties = function (mediaType) {
        return safeJsonParse(this.mediaCapture.GetAudioStreamProperties(mediaType));
    };
    AudioDeviceController.prototype.setMediaStreamPropertiesAsync = function (mediaType, encodingProperties) {
        if (encodingProperties) {
            return promisize(this.mediaCapture.SetAudioStreamPropertiesAsync, [mediaType, JSON.stringify(encodingProperties)]);
        }
    };
    return AudioDeviceController;
}());
var VideoDeviceController = /** @class */ (function () {
    function VideoDeviceController(mediaCapture) {
        this.mediaCapture = mediaCapture;
        this.brightness = new MediaCapablities(this.mediaCapture, 'brightness');
        this.contrast = new MediaCapablities(this.mediaCapture, 'contrast');
        this.exposure = new MediaCapablities(this.mediaCapture, 'exposure');
        this.focus = new MediaCapablities(this.mediaCapture, 'focus');
    }
    VideoDeviceController.prototype.getAvailableMediaStreamProperties = function (mediaType) {
        return safeJsonParse(this.mediaCapture.GetAvailableVideoStreamProperties(mediaType));
    };
    VideoDeviceController.prototype.getMediaStreamProperties = function (mediaType) {
        return safeJsonParse(this.mediaCapture.GetVideoStreamProperties(mediaType));
    };
    VideoDeviceController.prototype.setMediaStreamPropertiesAsync = function (mediaType, encodingProperties) {
        if (encodingProperties) {
            return promisize(this.mediaCapture.SetVideoStreamPropertiesAsync, [mediaType, JSON.stringify(encodingProperties)]);
        }
    };
    return VideoDeviceController;
}());
var MediaCapture = /** @class */ (function (_super) {
    media_capablity_extends(MediaCapture, _super);
    // private onfailed: any;
    // private camerastreamstatechanged: any;
    function MediaCapture() {
        var _this = this;
        var mediaCapture = shimContext.vantageSyncAPI.MediaCapture;
        _this = _super.call(this, mediaCapture, ['onfailed', 'oncamerastreamstatechanged']) || this;
        _this.mediaCapture = mediaCapture;
        _this.audioDeviceController = new AudioDeviceController(_this.mediaCapture);
        _this.videoDeviceController = new VideoDeviceController(_this.mediaCapture);
        return _this;
    }
    MediaCapture.prototype.initializeAsync = function (settings) {
        return media_capablity_awaiter(this, void 0, void 0, function () {
            return media_capablity_generator(this, function (_a) {
                if (settings) {
                    return [2 /*return*/, promisize(this.mediaCapture.InitializeAsync, [JSON.stringify(settings)], true)];
                }
                return [2 /*return*/];
            });
        });
    };
    MediaCapture.prototype.setEncodingPropertiesAsync = function (mediaType, mediaEncodingProperties, propertySet) {
        if (mediaEncodingProperties) {
            return promisize(this.mediaCapture.SetEncodingPropertiesAsync, [mediaType,
                JSON.stringify(mediaEncodingProperties),
                propertySet && JSON.stringify(propertySet)], true);
        }
    };
    MediaCapture.prototype.close = function () {
        // do nothing
        this.mediaCapture.Close();
    };
    return MediaCapture;
}(VantageEventListener));


;// CONCATENATED MODULE: ./src/win32-winrt-shim/winrt-injection/file-io.ts
var file_io_awaiter = (undefined && undefined.__awaiter) || function (thisArg, _arguments, P, generator) {
    function adopt(value) { return value instanceof P ? value : new P(function (resolve) { resolve(value); }); }
    return new (P || (P = Promise))(function (resolve, reject) {
        function fulfilled(value) { try { step(generator.next(value)); } catch (e) { reject(e); } }
        function rejected(value) { try { step(generator["throw"](value)); } catch (e) { reject(e); } }
        function step(result) { result.done ? resolve(result.value) : adopt(result.value).then(fulfilled, rejected); }
        step((generator = generator.apply(thisArg, _arguments || [])).next());
    });
};
var file_io_generator = (undefined && undefined.__generator) || function (thisArg, body) {
    var _ = { label: 0, sent: function() { if (t[0] & 1) throw t[1]; return t[1]; }, trys: [], ops: [] }, f, y, t, g;
    return g = { next: verb(0), "throw": verb(1), "return": verb(2) }, typeof Symbol === "function" && (g[Symbol.iterator] = function() { return this; }), g;
    function verb(n) { return function (v) { return step([n, v]); }; }
    function step(op) {
        if (f) throw new TypeError("Generator is already executing.");
        while (_) try {
            if (f = 1, y && (t = op[0] & 2 ? y["return"] : op[0] ? y["throw"] || ((t = y["return"]) && t.call(y), 0) : y.next) && !(t = t.call(y, op[1])).done) return t;
            if (y = 0, t) op = [op[0] & 2, t.value];
            switch (op[0]) {
                case 0: case 1: t = op; break;
                case 4: _.label++; return { value: op[1], done: false };
                case 5: _.label++; y = op[1]; op = [0]; continue;
                case 7: op = _.ops.pop(); _.trys.pop(); continue;
                default:
                    if (!(t = _.trys, t = t.length > 0 && t[t.length - 1]) && (op[0] === 6 || op[0] === 2)) { _ = 0; continue; }
                    if (op[0] === 3 && (!t || (op[1] > t[0] && op[1] < t[3]))) { _.label = op[1]; break; }
                    if (op[0] === 6 && _.label < t[1]) { _.label = t[1]; t = op; break; }
                    if (t && _.label < t[2]) { _.label = t[2]; _.ops.push(op); break; }
                    if (t[2]) _.ops.pop();
                    _.trys.pop(); continue;
            }
            op = body.call(thisArg, _);
        } catch (e) { op = [6, e]; y = 0; } finally { f = t = 0; }
        if (op[0] & 5) throw op[1]; return { value: op[0] ? op[1] : void 0, done: true };
    }
};



var LocalFolder = /** @class */ (function () {
    function LocalFolder() {
        var _this = this;
        this.getFileAsync = function (fileName) { return file_io_awaiter(_this, void 0, void 0, function () {
            var fileInfo;
            return file_io_generator(this, function (_a) {
                switch (_a.label) {
                    case 0: return [4 /*yield*/, promisize(shimContext.vantageAsyncAPI.FileIO.GetLocalFolderFileAsync, [fileName], true)];
                    case 1:
                        fileInfo = _a.sent();
                        return [2 /*return*/, safeJsonParse(fileInfo)];
                }
            });
        }); };
        this.createFileAsync = function (fileName, creationCollisionOption) { return file_io_awaiter(_this, void 0, void 0, function () {
            var fileInfo;
            return file_io_generator(this, function (_a) {
                switch (_a.label) {
                    case 0: return [4 /*yield*/, promisize(shimContext.vantageAsyncAPI.FileIO.CreateLocalFolderFileAsync, [fileName, creationCollisionOption], true)];
                    case 1:
                        fileInfo = _a.sent();
                        if (!fileInfo) {
                            return [2 /*return*/, null];
                        }
                        return [2 /*return*/, Object.assign({ creationOption: creationCollisionOption }, safeJsonParse(fileInfo))];
                }
            });
        }); };
        this.tryGetItemAsync = function (fileName) { return file_io_awaiter(_this, void 0, void 0, function () {
            return file_io_generator(this, function (_a) {
                return [2 /*return*/, promisize(shimContext.vantageAsyncAPI.FileIO.TryGetItemAsync, [fileName])];
            });
        }); };
    }
    Object.defineProperty(LocalFolder.prototype, "path", {
        get: function () {
            return shimContext.vantageSyncAPI.FileIO.LocalPath;
        },
        enumerable: false,
        configurable: true
    });
    return LocalFolder;
}());

var FileTypeChoices = /** @class */ (function () {
    function FileTypeChoices() {
    }
    FileTypeChoices.prototype.insert = function (title, fileTypes) {
        this.setting = { title: title, fileTypes: fileTypes };
        // console.debug(`the code insert ${title} - ${JSON.stringify(fileTypes)}`);
    };
    return FileTypeChoices;
}());

var File = /** @class */ (function () {
    function File() {
    }
    return File;
}());

var Picker = /** @class */ (function () {
    function Picker() {
        this.fileTypeChoices = new FileTypeChoices();
    }
    Picker.prototype.pickSaveFileAsync = function () {
        return file_io_awaiter(this, void 0, void 0, function () {
            var _a, title, fileTypes, path;
            return file_io_generator(this, function (_b) {
                switch (_b.label) {
                    case 0:
                        _a = this.fileTypeChoices.setting || {}, title = _a.title, fileTypes = _a.fileTypes;
                        return [4 /*yield*/, promisize(shimContext.vantageAsyncAPI.FileIO.ShowPickSaveFileAsync, [
                                title,
                                this.suggestedFileName,
                                (fileTypes && fileTypes.length > 0 && "".concat(title, " | ").concat(fileTypes.join(';'))) || null,
                            ])];
                    case 1:
                        path = _b.sent();
                        if (!path) {
                            return [2 /*return*/, null];
                        }
                        return [2 /*return*/, {
                                path: path,
                            }];
                }
            });
        });
    };
    return Picker;
}());

var Pickers = /** @class */ (function () {
    function Pickers() {
        this.FileSavePicker = Picker;
    }
    return Pickers;
}());

var FileIO = /** @class */ (function () {
    function FileIO() {
    }
    FileIO.prototype.readTextAsync = function (fileObj) {
        if (!fileObj.path) {
            throw new Error('file path could not be null');
        }
        return promisize(shimContext.vantageAsyncAPI.FileIO.ReadTextAsync, [fileObj.path]);
    };
    FileIO.prototype.writeTextAsync = function (fileObj, content) {
        if (!(fileObj === null || fileObj === void 0 ? void 0 : fileObj.path)) {
            throw new Error('file path could not be null');
        }
        return promisize(shimContext.vantageAsyncAPI.FileIO.WriteTextAsync, [fileObj.path, content]);
    };
    return FileIO;
}());

var DataReader = /** @class */ (function () {
    function DataReader(buffer) {
        this.unicodeEncoding = 0;
        this.buffer = buffer;
    }
    DataReader.prototype.readString = function (length) {
        return this.buffer.content.substring(0, length);
    };
    DataReader.prototype.close = function () {
        // do nothing
    };
    return DataReader;
}());

var Streams = /** @class */ (function () {
    function Streams() {
        this.DataReader = {
            fromBuffer: function (buffer) {
                return new DataReader(buffer);
            },
        };
        this.UnicodeEncoding = Object.freeze({
            utf8: 0,
            Utf16LE: 1,
            Utf16BE: 2,
        });
    }
    return Streams;
}());

var ApplicationData = /** @class */ (function () {
    function ApplicationData() {
        this.current = {
            localFolder: new LocalFolder(),
        };
    }
    return ApplicationData;
}());

var StorageFolder = /** @class */ (function () {
    function StorageFolder() {
        var _this = this;
        this.getFolderFromPathAsync = function (path) { return file_io_awaiter(_this, void 0, void 0, function () {
            var tempPath;
            return file_io_generator(this, function (_a) {
                tempPath = path || '';
                return [2 /*return*/, { path: path, name: tempPath.substring(tempPath.lastIndexOf('\\') + 1) }];
            });
        }); };
    }
    return StorageFolder;
}());
var Storage = /** @class */ (function () {
    function Storage() {
        this.CreationCollisionOption = Object.freeze({
            replaceExisting: 'replaceExisting',
        });
    }
    Object.defineProperty(Storage.prototype, "Pickers", {
        get: function () {
            return delayPropertyCreation(this, 'Pickers', function () { return new Pickers(); });
        },
        enumerable: false,
        configurable: true
    });
    Object.defineProperty(Storage.prototype, "FileIO", {
        get: function () {
            return delayPropertyCreation(this, 'FileIO', function () { return new FileIO(); });
        },
        enumerable: false,
        configurable: true
    });
    ;
    Object.defineProperty(Storage.prototype, "Streams", {
        get: function () {
            return delayPropertyCreation(this, 'Streams', function () { return new Streams(); });
        },
        enumerable: false,
        configurable: true
    });
    Object.defineProperty(Storage.prototype, "ApplicationData", {
        get: function () {
            return delayPropertyCreation(this, 'ApplicationData', function () { return new ApplicationModel().Package; });
        },
        enumerable: false,
        configurable: true
    });
    Object.defineProperty(Storage.prototype, "StorageFolder", {
        get: function () {
            return delayPropertyCreation(this, 'StorageFolder', function () { return new StorageFolder(); });
        },
        enumerable: false,
        configurable: true
    });
    return Storage;
}());


;// CONCATENATED MODULE: ./src/win32-winrt-shim/winrt-injection/application.ts



var VersionInfo = /** @class */ (function () {
    function VersionInfo() {
    }
    Object.defineProperty(VersionInfo.prototype, "deviceFamilyVersion", {
        get: function () {
            return shimContext.vantageSyncAPI.Shell.DeviceFamilyVersion;
        },
        enumerable: false,
        configurable: true
    });
    return VersionInfo;
}());

var PackageID = /** @class */ (function () {
    function PackageID() {
    }
    Object.defineProperty(PackageID.prototype, "version", {
        get: function () {
            return shimContext.vantageSyncAPI.Shell.ShellVersion;
        },
        enumerable: false,
        configurable: true
    });
    Object.defineProperty(PackageID.prototype, "familyName", {
        get: function () {
            return shimContext.vantageSyncAPI.Shell.PackageFamilyName;
        },
        enumerable: false,
        configurable: true
    });
    Object.defineProperty(PackageID.prototype, "architecture", {
        get: function () {
            return shimContext.vantageSyncAPI.Shell.CpuArchitecture;
        },
        enumerable: false,
        configurable: true
    });
    return PackageID;
}());

var ApplicationModel = /** @class */ (function () {
    function ApplicationModel() {
        this.Package = {
            current: new (/** @class */ (function () {
                function class_1() {
                    this.id = new PackageID();
                    this.localFolder = new LocalFolder();
                }
                return class_1;
            }()))(),
        };
    }
    return ApplicationModel;
}());

var LauncherOptions = /** @class */ (function () {
    function LauncherOptions() {
    }
    return LauncherOptions;
}());

var Launcher = /** @class */ (function () {
    function Launcher() {
    }
    Launcher.prototype.launchUriAsync = function (uri, options) {
        return promisize(shimContext.vantageAsyncAPI.Launcher.LaunchUriAsync, [
            uri.url,
            options === null || options === void 0 ? void 0 : options.targetApplicationPackageFamilyName,
        ]);
    };
    Launcher.prototype.launchFolderAsync = function (fileObj) {
        var path = (fileObj || {}).path;
        return promisize(shimContext.vantageAsyncAPI.Launcher.LaunchFolderAsync, [path], true);
    };
    Launcher.prototype.queryUriSupportAsync = function (uri, supportType, packageName) {
        return promisize(shimContext.vantageAsyncAPI.Launcher.QueryUriSupportAsync, [uri.url, supportType, packageName]);
    };
    return Launcher;
}());


;// CONCATENATED MODULE: ./src/win32-winrt-shim/winrt-injection/security.ts


var ConvertStringToBinaryRequest = /** @class */ (function () {
    function ConvertStringToBinaryRequest(source, encoding) {
        this.source = source;
        this.encoding = encoding;
    }
    return ConvertStringToBinaryRequest;
}());

var HashDataRequest = /** @class */ (function () {
    function HashDataRequest(sourceBinaryRequest, algorithm) {
        this.algorithm = algorithm;
        this.encoding = sourceBinaryRequest.encoding;
        this.source = sourceBinaryRequest.source;
    }
    return HashDataRequest;
}());

var HashProvider = /** @class */ (function () {
    function HashProvider(algorithm) {
        this.algorithm = algorithm;
    }
    HashProvider.prototype.hashData = function (sourceBinaryRequest) {
        return new HashDataRequest(sourceBinaryRequest, this.algorithm);
    };
    return HashProvider;
}());

var Security = /** @class */ (function () {
    function Security() {
        this.Cryptography = {
            BinaryStringEncoding: BinaryStringEncoding,
            CryptographicBuffer: new (/** @class */ (function () {
                function class_1() {
                }
                class_1.prototype.convertStringToBinary = function (source, encoding) {
                    return new ConvertStringToBinaryRequest(source, encoding);
                };
                class_1.prototype.encodeToHexString = function (hashDataRequest) {
                    return shimContext.vantageSyncAPI.Misc.GetHash(hashDataRequest.source, hashDataRequest.algorithm);
                };
                return class_1;
            }()))(),
            Core: {
                HashAlgorithmProvider: new (/** @class */ (function () {
                    function class_2() {
                    }
                    class_2.prototype.openAlgorithm = function (algorithm) {
                        return new HashProvider(algorithm);
                    };
                    return class_2;
                }()))(),
            },
        };
    }
    return Security;
}());


;// CONCATENATED MODULE: ./src/win32-winrt-shim/winrt-injection/graphics.ts
var DisplayOrientations;
(function (DisplayOrientations) {
    DisplayOrientations[DisplayOrientations["landscape"] = 0] = "landscape";
    DisplayOrientations[DisplayOrientations["portrait"] = 1] = "portrait";
    DisplayOrientations[DisplayOrientations["landscapeFlipped"] = 2] = "landscapeFlipped";
    DisplayOrientations[DisplayOrientations["portraitFlipped"] = 3] = "portraitFlipped";
})(DisplayOrientations || (DisplayOrientations = {}));
var StandardOrientationType;
(function (StandardOrientationType) {
    StandardOrientationType["portrait-primary"] = "portrait-primary";
    StandardOrientationType["portrait-secondary"] = "portrait-secondary";
    StandardOrientationType["landscape-primary"] = "landscape-primary";
    StandardOrientationType["landscape-secondary"] = "landscape-secondary";
})(StandardOrientationType || (StandardOrientationType = {}));
var CurrentView = /** @class */ (function () {
    function CurrentView() {
        var _this = this;
        this.callbackArray = [];
        this.wrapCallback = function (event) {
            _this.callbackArray.forEach(function (callback) {
                try {
                    callback === null || callback === void 0 ? void 0 : callback({
                        target: {
                            currentOrientation: event === null || event === void 0 ? void 0 : event.target.type,
                        },
                    });
                }
                catch (ex) {
                    console.error(ex);
                }
            });
        };
    }
    Object.defineProperty(CurrentView.prototype, "currentOrientation", {
        get: function () {
            switch (screen.orientation.type) {
                case StandardOrientationType['landscape-primary']:
                    return DisplayOrientations.landscape;
                case StandardOrientationType['landscape-secondary']:
                    return DisplayOrientations.landscapeFlipped;
                case StandardOrientationType['portrait-primary']:
                    return DisplayOrientations.portrait;
                case StandardOrientationType['portrait-secondary']:
                    return DisplayOrientations.portraitFlipped;
            }
        },
        enumerable: false,
        configurable: true
    });
    CurrentView.prototype.removeEventListener = function (eventName, callback) {
        if (!callback || this.callbackArray.length === 0) {
            return;
        }
        this.callbackArray = this.callbackArray.filter(function (item) { return item != callback; });
        if (this.callbackArray.length === 0) {
            screen.orientation.removeEventListener('change', this.wrapCallback);
        }
    };
    CurrentView.prototype.addEventListener = function (eventName, callback) {
        if (!eventName || !callback) {
            return;
        }
        this.callbackArray.push(callback);
        if (this.callbackArray.length === 1) {
            screen.orientation.addEventListener('change', this.wrapCallback);
        }
    };
    return CurrentView;
}());
var DisplayInformation = /** @class */ (function () {
    function DisplayInformation() {
        this.currentView = new CurrentView();
    }
    DisplayInformation.prototype.getForCurrentView = function () {
        return this.currentView;
    };
    return DisplayInformation;
}());
var Graphics = /** @class */ (function () {
    function Graphics() {
        this.Display = {
            DisplayOrientations: DisplayOrientations,
            DisplayInformation: new DisplayInformation(),
        };
    }
    return Graphics;
}());


;// CONCATENATED MODULE: ./src/win32-winrt-shim/winrt-injection/winrt-shim.main.ts









var System = /** @class */ (function () {
    function System() {
        this.Profile = {
            AnalyticsInfo: {
                versionInfo: new VersionInfo(),
            },
        };
        this.ProcessorArchitecture = ProcessorArchitecture;
        this.LauncherOptions = LauncherOptions;
        this.Launcher = new Launcher();
        this.Power = new Power();
    }
    return System;
}());

var winRT = new /** @class */ (function () {
    function class_1() {
        this.Media = {
            Capture: {
                MediaStreamType: Object.freeze({
                    VideoPreview: 0,
                    VideoRecord: 1,
                    Audio: 2,
                    Photo: 3
                }),
                MediaCapture: MediaCapture,
                MediaCaptureInitializationSettings: MediaCaptureInitializationSettings,
            },
            Devices: {
                MediaDevice: {
                    getDefaultAudioCaptureId: function (id) {
                        return id.toString();
                    },
                },
            },
        };
    }
    Object.defineProperty(class_1.prototype, "Storage", {
        get: function () {
            return delayPropertyCreation(this, 'Storage', function () { return new Storage(); });
        },
        enumerable: false,
        configurable: true
    });
    Object.defineProperty(class_1.prototype, "ApplicationModel", {
        get: function () {
            return delayPropertyCreation(this, 'ApplicationModel', function () { return new ApplicationModel(); });
        },
        enumerable: false,
        configurable: true
    });
    Object.defineProperty(class_1.prototype, "Devices", {
        get: function () {
            return delayPropertyCreation(this, 'Devices', function () { return new Devices(); });
        },
        enumerable: false,
        configurable: true
    });
    Object.defineProperty(class_1.prototype, "Web", {
        get: function () {
            return delayPropertyCreation(this, 'Web', function () { return new Web(); });
        },
        enumerable: false,
        configurable: true
    });
    Object.defineProperty(class_1.prototype, "Foundation", {
        get: function () {
            return delayPropertyCreation(this, 'Foundation', function () { return new Foundation(); });
        },
        enumerable: false,
        configurable: true
    });
    Object.defineProperty(class_1.prototype, "System", {
        get: function () {
            return delayPropertyCreation(this, 'System', function () { return new System(); });
        },
        enumerable: false,
        configurable: true
    });
    Object.defineProperty(class_1.prototype, "Globalization", {
        get: function () {
            return delayPropertyCreation(this, 'Globalization', function () { return new Globalization(); });
        },
        enumerable: false,
        configurable: true
    });
    Object.defineProperty(class_1.prototype, "Security", {
        get: function () {
            return delayPropertyCreation(this, 'Security', function () { return new Security(); });
        },
        enumerable: false,
        configurable: true
    });
    Object.defineProperty(class_1.prototype, "Graphics", {
        get: function () {
            return delayPropertyCreation(this, 'Graphics', function () { return new Graphics(); });
        },
        enumerable: false,
        configurable: true
    });
    return class_1;
}());

;// CONCATENATED MODULE: ./src/win32-winrt-shim/shell-injection/settings/gpu-over-clock-rpc-client.ts


var GpuOverClockRpcClient = /** @class */ (function () {
    function GpuOverClockRpcClient() {
        this.eventUsedCount = 0;
        this.onstatusupdated = null; // event EventHandler<string>
    }
    GpuOverClockRpcClient.createProxy = function () {
        return createVantageObjectProxy(GpuOverClockRpcClient, shimContext.vantageSyncAPI.GpuOverClockRpcClient, new Set(['onstatusupdated']), new Set(['getGpuOverClockSetting']));
    };
    GpuOverClockRpcClient.prototype.registerCallback = function () {
        return this.eventUsedCount;
    };
    GpuOverClockRpcClient.prototype.unRegisterCallback = function () {
        return this.eventUsedCount;
    };
    GpuOverClockRpcClient.prototype.getGpuOverClockSetting = function () {
        return JSON.stringify({
            available: false,
            enabled: false,
            freq: 0,
            errorCode: -1,
        });
    };
    GpuOverClockRpcClient.prototype.gpuOverClockEnabled = function (enabled) {
        return 0;
    };
    GpuOverClockRpcClient.prototype.reConnect = function () {
        // do nothing
    };
    return GpuOverClockRpcClient;
}());

GpuOverClockRpcClient.prototype.eventUsedCount = 0;
GpuOverClockRpcClient.prototype.onstatusupdated = null;

;// CONCATENATED MODULE: ./src/win32-winrt-shim/vantage-api-shim.ts



















function setupVantageApiShim() {
    var winRTShim = new /** @class */ (function () {
        function class_1() {
            this.VantageShellExtension = new /** @class */ (function () {
                function class_2() {
                    this.Logger = Logger;
                    this.MsWebviewHelper = MsWebviewHelper;
                    this.ForteRpcClient = ForteRpcClient;
                    this.AudioClient = AudioClient;
                    this.DolbyRpcClient = DolbyRpcClient;
                    this.DolbyFusionRpcClient = DolbyFusionRpcClient;
                    this.VantageRpcClientEx = VantageRpcClientEx;
                    this.MetricsClient = MetricsClient;
                    this.SmartMotionAlertRpcClient = SmartMotionAlertRpcClient.createProxy;
                    this.PowerClient = PowerClient.createProxy;
                    this.HumanPresenceDetectionRpcClient = HumanPresenceDetectionRpcClient.createProxy;
                    this.GpuOverClockRpcClient = GpuOverClockRpcClient.createProxy;
                    this.Utils = {
                        MSStore: MSStore,
                    };
                }
                Object.defineProperty(class_2.prototype, "Metrics", {
                    get: function () {
                        return delayPropertyCreation(this, 'Metrics', function () { return new Metrics(); });
                    },
                    enumerable: false,
                    configurable: true
                });
                return class_2;
            }());
            this.Windows = winRT;
        }
        Object.defineProperty(class_1.prototype, "NetworkListener", {
            get: function () {
                return delayPropertyCreation(this, 'NetworkListener', NetworkListener.createProxy);
            },
            enumerable: false,
            configurable: true
        });
        Object.defineProperty(class_1.prototype, "VantageStub", {
            get: function () {
                return delayPropertyCreation(this, 'VantageStub', VantageStub.createProxy);
            },
            enumerable: false,
            configurable: true
        });
        return class_1;
    }());
    copyProperties(window, winRTShim);
    // Object.assign(window, accessLoggingInterceptor(winRTShim));
}

;// CONCATENATED MODULE: ./src/bootstrap.ts


console.log('inject script: setupVantageShellApi');
function registerVantageHotKey() {
    window.addEventListener('keydown', function (event) {
        var keyInfo = {
            key: event.key,
            keyCode: event.keyCode,
            ctrlKey: event.ctrlKey,
            altKey: event.altKey,
            shiftKey: event.shiftKey,
        };
        shimContext.vantageSyncAPI.Hotkey.OnKeyDown(JSON.stringify(keyInfo));
    });
}
function bootstrap() {
    if (!shimContext) {
        return false;
    }
    registerVantageHotKey();
    setupVantageApiShim();
    return true;
}
var result = bootstrap();

/******/ })()
;