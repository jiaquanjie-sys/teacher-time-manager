(function dartProgram(){function copyProperties(a,b){var t=Object.keys(a)
for(var s=0;s<t.length;s++){var r=t[s]
b[r]=a[r]}}function mixinPropertiesHard(a,b){var t=Object.keys(a)
for(var s=0;s<t.length;s++){var r=t[s]
if(!b.hasOwnProperty(r)){b[r]=a[r]}}}function mixinPropertiesEasy(a,b){Object.assign(b,a)}var z=function(){var t=function(){}
t.prototype={p:{}}
var s=new t()
if(!(Object.getPrototypeOf(s)&&Object.getPrototypeOf(s).p===t.prototype.p))return false
try{if(typeof navigator!="undefined"&&typeof navigator.userAgent=="string"&&navigator.userAgent.indexOf("Chrome/")>=0)return true
if(typeof version=="function"&&version.length==0){var r=version()
if(/^\d+\.\d+\.\d+\.\d+$/.test(r))return true}}catch(q){}return false}()
function inherit(a,b){a.prototype.constructor=a
a.prototype["$i"+a.name]=a
if(b!=null){if(z){Object.setPrototypeOf(a.prototype,b.prototype)
return}var t=Object.create(b.prototype)
copyProperties(a.prototype,t)
a.prototype=t}}function inheritMany(a,b){for(var t=0;t<b.length;t++){inherit(b[t],a)}}function mixinEasy(a,b){mixinPropertiesEasy(b.prototype,a.prototype)
a.prototype.constructor=a}function mixinHard(a,b){mixinPropertiesHard(b.prototype,a.prototype)
a.prototype.constructor=a}function lazy(a,b,c,d){var t=a
a[b]=t
a[c]=function(){if(a[b]===t){a[b]=d()}a[c]=function(){return this[b]}
return a[b]}}function lazyFinal(a,b,c,d){var t=a
a[b]=t
a[c]=function(){if(a[b]===t){var s=d()
if(a[b]!==t){A.n9(b)}a[b]=s}var r=a[b]
a[c]=function(){return r}
return r}}function makeConstList(a,b){if(b!=null)A.e(a,b)
a.$flags=7
return a}function convertToFastObject(a){function t(){}t.prototype=a
new t()
return a}function convertAllToFastObject(a){for(var t=0;t<a.length;++t){convertToFastObject(a[t])}}var y=0
function instanceTearOffGetter(a,b){var t=null
return a?function(c){if(t===null)t=A.ie(b)
return new t(c,this)}:function(){if(t===null)t=A.ie(b)
return new t(this,null)}}function staticTearOffGetter(a){var t=null
return function(){if(t===null)t=A.ie(a).prototype
return t}}var x=0
function tearOffParameters(a,b,c,d,e,f,g,h,i,j){if(typeof h=="number"){h+=x}return{co:a,iS:b,iI:c,rC:d,dV:e,cs:f,fs:g,fT:h,aI:i||0,nDA:j}}function installStaticTearOff(a,b,c,d,e,f,g,h){var t=tearOffParameters(a,true,false,c,d,e,f,g,h,false)
var s=staticTearOffGetter(t)
a[b]=s}function installInstanceTearOff(a,b,c,d,e,f,g,h,i,j){c=!!c
var t=tearOffParameters(a,false,c,d,e,f,g,h,i,!!j)
var s=instanceTearOffGetter(c,t)
a[b]=s}function setOrUpdateInterceptorsByTag(a){var t=v.interceptorsByTag
if(!t){v.interceptorsByTag=a
return}copyProperties(a,t)}function setOrUpdateLeafTags(a){var t=v.leafTags
if(!t){v.leafTags=a
return}copyProperties(a,t)}function updateTypes(a){var t=v.types
var s=t.length
t.push.apply(t,a)
return s}function updateHolder(a,b){copyProperties(b,a)
return a}var hunkHelpers=function(){var t=function(a,b,c,d,e){return function(f,g,h,i){return installInstanceTearOff(f,g,a,b,c,d,[h],i,e,false)}},s=function(a,b,c,d){return function(e,f,g,h){return installStaticTearOff(e,f,a,b,c,[g],h,d)}}
return{inherit:inherit,inheritMany:inheritMany,mixin:mixinEasy,mixinHard:mixinHard,installStaticTearOff:installStaticTearOff,installInstanceTearOff:installInstanceTearOff,_instance_0u:t(0,0,null,["$0"],0),_instance_1u:t(0,1,null,["$1"],0),_instance_2u:t(0,2,null,["$2"],0),_instance_0i:t(1,0,null,["$0"],0),_instance_1i:t(1,1,null,["$1"],0),_instance_2i:t(1,2,null,["$2"],0),_static_0:s(0,null,["$0"],0),_static_1:s(1,null,["$1"],0),_static_2:s(2,null,["$2"],0),makeConstList:makeConstList,lazy:lazy,lazyFinal:lazyFinal,updateHolder:updateHolder,convertToFastObject:convertToFastObject,updateTypes:updateTypes,setOrUpdateInterceptorsByTag:setOrUpdateInterceptorsByTag,setOrUpdateLeafTags:setOrUpdateLeafTags}}()
function initializeDeferredHunk(a){x=v.types.length
a(hunkHelpers,v,w,$)}var J={
il(a,b,c,d){return{i:a,p:b,e:c,x:d}},
hk(a){var t,s,r,q,p,o="_$dart_js",n=a[v.dispatchPropertyName]
if(n==null)if($.ij==null){A.mU()
n=a[v.dispatchPropertyName]}if(n!=null){t=n.p
if(!1===t)return n.i
if(!0===t)return a
s=Object.getPrototypeOf(a)
if(t===s)return n.i
if(n.e===s)throw A.a(A.j3("Return interceptor for "+A.l(t(a,n))))}r=a.constructor
if(r==null)q=null
else{p=$.fq
if(p==null)p=$.fq=A.hj(o)
q=r[p]}if(q!=null)return q
q=A.mZ(a)
if(q!=null)return q
if(typeof a=="function")return B.at
t=Object.getPrototypeOf(a)
if(t==null)return B.a0
if(t===Object.prototype)return B.a0
if(typeof r=="function"){p=$.fq
if(p==null)p=$.fq=A.hj(o)
Object.defineProperty(r,p,{value:B.J,enumerable:false,writable:true,configurable:true})
return B.J}return B.J},
kX(a,b){if(a<0||a>4294967295)throw A.a(A.av(a,0,4294967295,"length",null))
return J.kY(new Array(a),b)},
iL(a,b){if(a<0)throw A.a(A.bo("Length must be a non-negative integer: "+a))
return A.e(new Array(a),b.k("y<0>"))},
kY(a,b){var t=A.e(a,b.k("y<0>"))
t.$flags=1
return t},
kZ(a,b){var t=u.e8
return J.kw(t.a(a),t.a(b))},
iM(a){if(a<256)switch(a){case 9:case 10:case 11:case 12:case 13:case 32:case 133:case 160:return!0
default:return!1}switch(a){case 5760:case 8192:case 8193:case 8194:case 8195:case 8196:case 8197:case 8198:case 8199:case 8200:case 8201:case 8202:case 8232:case 8233:case 8239:case 8287:case 12288:case 65279:return!0
default:return!1}},
l_(a,b){var t,s
for(t=a.length;b<t;){s=a.charCodeAt(b)
if(s!==32&&s!==13&&!J.iM(s))break;++b}return b},
iN(a,b){var t,s,r
for(t=a.length;b>0;b=s){s=b-1
if(!(s<t))return A.b(a,s)
r=a.charCodeAt(s)
if(r!==32&&r!==13&&!J.iM(r))break}return b},
bz(a){if(typeof a=="number"){if(Math.floor(a)==a)return J.cF.prototype
return J.dC.prototype}if(typeof a=="string")return J.bq.prototype
if(a==null)return J.cG.prototype
if(typeof a=="boolean")return J.dB.prototype
if(Array.isArray(a))return J.y.prototype
if(typeof a!="object"){if(typeof a=="function")return J.b4.prototype
if(typeof a=="symbol")return J.cj.prototype
if(typeof a=="bigint")return J.ci.prototype
return a}if(a instanceof A.t)return a
return J.hk(a)},
cy(a){if(typeof a=="string")return J.bq.prototype
if(a==null)return a
if(Array.isArray(a))return J.y.prototype
if(typeof a!="object"){if(typeof a=="function")return J.b4.prototype
if(typeof a=="symbol")return J.cj.prototype
if(typeof a=="bigint")return J.ci.prototype
return a}if(a instanceof A.t)return a
return J.hk(a)},
bm(a){if(a==null)return a
if(Array.isArray(a))return J.y.prototype
if(typeof a!="object"){if(typeof a=="function")return J.b4.prototype
if(typeof a=="symbol")return J.cj.prototype
if(typeof a=="bigint")return J.ci.prototype
return a}if(a instanceof A.t)return a
return J.hk(a)},
mN(a){if(typeof a=="number")return J.ch.prototype
if(typeof a=="string")return J.bq.prototype
if(a==null)return a
if(!(a instanceof A.t))return J.bT.prototype
return a},
jK(a){if(typeof a=="string")return J.bq.prototype
if(a==null)return a
if(!(a instanceof A.t))return J.bT.prototype
return a},
mO(a){if(a==null)return a
if(typeof a!="object"){if(typeof a=="function")return J.b4.prototype
if(typeof a=="symbol")return J.cj.prototype
if(typeof a=="bigint")return J.ci.prototype
return a}if(a instanceof A.t)return a
return J.hk(a)},
H(a,b){if(a==null)return b==null
if(typeof a!="object")return b!=null&&a===b
return J.bz(a).N(a,b)},
c7(a,b){if(typeof b==="number")if(Array.isArray(a)||typeof a=="string"||A.mX(a,a[v.dispatchPropertyName]))if(b>>>0===b&&b<a.length)return a[b]
return J.cy(a).h(a,b)},
hF(a,b,c){return J.bm(a).i(a,b,c)},
b0(a,b){return J.bm(a).j(a,b)},
iA(a,b){return J.bm(a).u(a,b)},
iB(a,b){return J.jK(a).b4(a,b)},
ku(a,b,c){return J.jK(a).b5(a,b,c)},
kv(a){return J.mO(a).cE(a)},
kw(a,b){return J.mN(a).n(a,b)},
kx(a,b){return J.cy(a).t(a,b)},
hG(a,b){return J.bm(a).a4(a,b)},
ky(a,b,c,d){return J.bm(a).O(a,b,c,d)},
az(a){return J.bz(a).gS(a)},
ed(a){return J.cy(a).ga0(a)},
kz(a){return J.cy(a).gaK(a)},
bB(a){return J.bm(a).gv(a)},
c8(a){return J.cy(a).gD(a)},
iC(a){return J.bz(a).ga1(a)},
kA(a,b){return J.bm(a).br(a,b)},
kB(a,b){return J.bm(a).a6(a,b)},
b1(a){return J.bz(a).p(a)},
kC(a,b){return J.bm(a).cU(a,b)},
dz:function dz(){},
dB:function dB(){},
cG:function cG(){},
cI:function cI(){},
br:function br(){},
dL:function dL(){},
bT:function bT(){},
b4:function b4(){},
ci:function ci(){},
cj:function cj(){},
y:function y(a){this.$ti=a},
dA:function dA(){},
ez:function ez(a){this.$ti=a},
cB:function cB(a,b,c){var _=this
_.a=a
_.b=b
_.c=0
_.d=null
_.$ti=c},
ch:function ch(){},
cF:function cF(){},
dC:function dC(){},
bq:function bq(){}},A={hL:function hL(){},
iP(a){return new A.cK("Field '"+a+"' has been assigned during initialization.")},
bt(a,b){a=a+b&536870911
a=a+((a&524287)<<10)&536870911
return a^a>>>6},
hY(a){a=a+((a&67108863)<<3)&536870911
a^=a>>>11
return a+((a&16383)<<15)&536870911},
e9(a,b,c){return a},
ik(a){var t,s
for(t=$.ay.length,s=0;s<t;++s)if(a===$.ay[s])return!0
return!1},
d1(a,b,c,d){A.hS(b,"start")
if(c!=null){A.hS(c,"end")
if(b>c)A.K(A.av(b,0,c,"start",null))}return new A.d0(a,b,c,d.k("d0<0>"))},
hR(a,b,c,d){if(u.gw.b(a))return new A.bE(a,b,c.k("@<0>").ad(d).k("bE<1,2>"))
return new A.bL(a,b,c.k("@<0>").ad(d).k("bL<1,2>"))},
bH(){return new A.co("No element")},
hJ(){return new A.co("Too many elements")},
cK:function cK(a){this.a=a},
f8:function f8(){},
L:function L(){},
a0:function a0(){},
d0:function d0(a,b,c,d){var _=this
_.a=a
_.b=b
_.c=c
_.$ti=d},
au:function au(a,b,c){var _=this
_.a=a
_.b=b
_.c=0
_.d=null
_.$ti=c},
bL:function bL(a,b,c){this.a=a
this.b=b
this.$ti=c},
bE:function bE(a,b,c){this.a=a
this.b=b
this.$ti=c},
cO:function cO(a,b,c){var _=this
_.a=null
_.b=a
_.c=b
_.$ti=c},
R:function R(a,b,c){this.a=a
this.b=b
this.$ti=c},
V:function V(a,b,c){this.a=a
this.b=b
this.$ti=c},
bV:function bV(a,b,c){this.a=a
this.b=b
this.$ti=c},
bW:function bW(a,b){this.a=a
this.$ti=b},
d5:function d5(a,b){this.a=a
this.$ti=b},
ce:function ce(){},
bP:function bP(a,b){this.a=a
this.$ti=b},
kN(){throw A.a(A.d4("Cannot modify unmodifiable Map"))},
kO(){throw A.a(A.d4("Cannot modify constant Set"))},
jZ(a){var t=A.jY(a)
if(t!=null)return t
return"minified:"+a},
mX(a,b){var t
if(b!=null){t=b.x
if(t!=null)return t}return u.aU.b(a)},
l(a){var t
if(typeof a=="string")return a
if(typeof a=="number"){if(a!==0)return""+a}else if(!0===a)return"true"
else if(!1===a)return"false"
else if(a==null)return"null"
t=J.b1(a)
return t},
cV(a){var t,s=$.iU
if(s==null)s=$.iU=Symbol("identityHashCode")
t=a[s]
if(t==null){t=Math.random()*0x3fffffff|0
a[s]=t}return t},
iV(a,b){var t,s,r,q,p,o=null,n=/^\s*[+-]?((0x[a-f0-9]+)|(\d+)|([a-z0-9]+))\s*$/i.exec(a)
if(n==null)return o
if(3>=n.length)return A.b(n,3)
t=n[3]
if(b==null){if(t!=null)return parseInt(a,10)
if(n[2]!=null)return parseInt(a,16)
return o}if(b<2||b>36)throw A.a(A.av(b,2,36,"radix",o))
if(b===10&&t!=null)return parseInt(a,10)
if(b<10||t==null){s=b<=10?47+b:86+b
r=n[1]
for(q=r.length,p=0;p<q;++p)if((r.charCodeAt(p)|32)>s)return o}return parseInt(a,b)},
dM(a){var t,s,r,q
if(a instanceof A.t)return A.ax(A.c4(a),null)
t=J.bz(a)
if(t===B.as||t===B.au||u.ak.b(a)){s=B.K(a)
if(s!=="Object"&&s!=="")return s
r=a.constructor
if(typeof r=="function"){q=r.name
if(typeof q=="string"&&q!=="Object"&&q!=="")return q}}return A.ax(A.c4(a),null)},
iW(a){var t,s,r
if(a==null||typeof a=="number"||A.a5(a))return J.b1(a)
if(typeof a=="string")return JSON.stringify(a)
if(a instanceof A.bp)return a.p(0)
if(a instanceof A.aw)return a.cw(!0)
t=$.kk()
for(s=0;s<1;++s){r=t[s].eq(a)
if(r!=null)return r}return"Instance of '"+A.dM(a)+"'"},
ak(a){var t
if(0<=a){if(a<=65535)return String.fromCharCode(a)
if(a<=1114111){t=a-65536
return String.fromCharCode((B.b.aG(t,10)|55296)>>>0,t&1023|56320)}}throw A.a(A.av(a,0,1114111,null,null))},
b(a,b){if(a==null)J.c8(a)
throw A.a(A.jH(a,b))},
jH(a,b){var t,s="index"
if(!A.c2(b))return new A.aS(!0,b,s,null)
t=A.c1(J.c8(a))
if(b<0||b>=t)return A.hI(b,t,a,s)
return A.iX(b,s)},
mI(a,b,c){if(a>c)return A.av(a,0,c,"start",null)
if(b!=null)if(b<a||b>c)return A.av(b,a,c,"end",null)
return new A.aS(!0,b,"end",null)},
id(a){return new A.aS(!0,a,null,null)},
a(a){return A.ab(a,new Error())},
ab(a,b){var t
if(a==null)a=new A.d2()
b.dartException=a
t=A.na
if("defineProperty" in Object){Object.defineProperty(b,"message",{get:t})
b.name=""}else b.toString=t
return b},
na(){return J.b1(this.dartException)},
K(a,b){throw A.ab(a,b==null?new Error():b)},
U(a,b,c){var t
if(b==null)b=0
if(c==null)c=0
t=Error()
A.K(A.lZ(a,b,c),t)},
lZ(a,b,c){var t,s,r,q,p,o,n,m,l
if(typeof b=="string")t=b
else{s="[]=;add;removeWhere;retainWhere;removeRange;setRange;setInt8;setInt16;setInt32;setUint8;setUint16;setUint32;setFloat32;setFloat64".split(";")
r=s.length
q=b
if(q>r){c=q/r|0
q%=r}t=s[q]}p=typeof c=="string"?c:"modify;remove from;add to".split(";")[c]
o=u.j.b(a)?"list":"ByteData"
n=a.$flags|0
m="a "
if((n&4)!==0)l="constant "
else if((n&2)!==0){l="unmodifiable "
m="an "}else l=(n&1)!==0?"fixed-length ":""
return new A.d3("'"+t+"': Cannot "+p+" "+m+l+o)},
i(a){throw A.a(A.aj(a))},
bd(a){var t,s,r,q,p,o
a=A.jR(a.replace(String({}),"$receiver$"))
t=a.match(/\\\$[a-zA-Z]+\\\$/g)
if(t==null)t=A.e([],u.s)
s=t.indexOf("\\$arguments\\$")
r=t.indexOf("\\$argumentsExpr\\$")
q=t.indexOf("\\$expr\\$")
p=t.indexOf("\\$method\\$")
o=t.indexOf("\\$receiver\\$")
return new A.fa(a.replace(new RegExp("\\\\\\$arguments\\\\\\$","g"),"((?:x|[^x])*)").replace(new RegExp("\\\\\\$argumentsExpr\\\\\\$","g"),"((?:x|[^x])*)").replace(new RegExp("\\\\\\$expr\\\\\\$","g"),"((?:x|[^x])*)").replace(new RegExp("\\\\\\$method\\\\\\$","g"),"((?:x|[^x])*)").replace(new RegExp("\\\\\\$receiver\\\\\\$","g"),"((?:x|[^x])*)"),s,r,q,p,o)},
fb(a){return function($expr$){var $argumentsExpr$="$arguments$"
try{$expr$.$method$($argumentsExpr$)}catch(t){return t.message}}(a)},
j2(a){return function($expr$){try{$expr$.$method$}catch(t){return t.message}}(a)},
hM(a,b){var t=b==null,s=t?null:b.method
return new A.dD(a,s,t?null:b.receiver)},
aI(a){if(a==null)return new A.eH(a)
if(typeof a!=="object")return a
if("dartException" in a)return A.c6(a,a.dartException)
return A.my(a)},
c6(a,b){if(u.bU.b(b))if(b.$thrownJsError==null)b.$thrownJsError=a
return b},
my(a){var t,s,r,q,p,o,n,m,l,k,j,i,h
if(!("message" in a))return a
t=a.message
if("number" in a&&typeof a.number=="number"){s=a.number
r=s&65535
if((B.b.aG(s,16)&8191)===10)switch(r){case 438:return A.c6(a,A.hM(A.l(t)+" (Error "+r+")",null))
case 445:case 5007:A.l(t)
return A.c6(a,new A.cT())}}if(a instanceof TypeError){q=$.k3()
p=$.k4()
o=$.k5()
n=$.k6()
m=$.k9()
l=$.ka()
k=$.k8()
$.k7()
j=$.kc()
i=$.kb()
h=q.ag(t)
if(h!=null)return A.c6(a,A.hM(A.w(t),h))
else{h=p.ag(t)
if(h!=null){h.method="call"
return A.c6(a,A.hM(A.w(t),h))}else if(o.ag(t)!=null||n.ag(t)!=null||m.ag(t)!=null||l.ag(t)!=null||k.ag(t)!=null||n.ag(t)!=null||j.ag(t)!=null||i.ag(t)!=null){A.w(t)
return A.c6(a,new A.cT())}}return A.c6(a,new A.dX(typeof t=="string"?t:""))}if(a instanceof RangeError){if(typeof t=="string"&&t.indexOf("call stack")!==-1)return new A.d_()
t=function(b){try{return String(b)}catch(g){}return null}(a)
return A.c6(a,new A.aS(!1,null,null,typeof t=="string"?t.replace(/^RangeError:\s*/,""):t))}if(typeof InternalError=="function"&&a instanceof InternalError)if(typeof t=="string"&&t==="too much recursion")return new A.d_()
return a},
im(a){if(a==null)return J.az(a)
if(typeof a=="object")return A.cV(a)
return J.az(a)},
mz(a){if(typeof a=="number")return B.q.gS(a)
if(a instanceof A.e8)return A.cV(a)
if(a instanceof A.aw)return a.gS(a)
return A.im(a)},
mL(a,b){var t,s,r,q=a.length
for(t=0;t<q;t=r){s=t+1
r=s+1
b.i(0,a[t],a[s])}return b},
mM(a,b){var t,s=a.length
for(t=0;t<s;++t)b.j(0,a[t])
return b},
ma(a,b,c,d,e,f){u.Z.a(a)
switch(A.c1(b)){case 0:return a.$0()
case 1:return a.$1(c)
case 2:return a.$2(c,d)
case 3:return a.$3(c,d,e)
case 4:return a.$4(c,d,e,f)}throw A.a(A.kQ("Unsupported number of arguments for wrapped closure"))},
mA(a,b){var t=a.$identity
if(!!t)return t
t=A.mB(a,b)
a.$identity=t
return t},
mB(a,b){var t
switch(b){case 0:t=a.$0
break
case 1:t=a.$1
break
case 2:t=a.$2
break
case 3:t=a.$3
break
case 4:t=a.$4
break
default:t=null}if(t!=null)return t.bind(a)
return function(c,d,e){return function(f,g,h,i){return e(c,d,f,g,h,i)}}(a,b,A.ma)},
kL(a1){var t,s,r,q,p,o,n,m,l,k,j=a1.co,i=a1.iS,h=a1.iI,g=a1.nDA,f=a1.aI,e=a1.fs,d=a1.cs,c=e[0],b=d[0],a=j[c],a0=a1.fT
a0.toString
t=i?Object.create(new A.dS().constructor.prototype):Object.create(new A.c9(null,null).constructor.prototype)
t.$initialize=t.constructor
s=i?function static_tear_off(){this.$initialize()}:function tear_off(a2,a3){this.$initialize(a2,a3)}
t.constructor=s
s.prototype=t
t.$_name=c
t.$_target=a
r=!i
if(r)q=A.iI(c,a,h,g)
else{t.$static_name=c
q=a}t.$S=A.kH(a0,i,h)
t[b]=q
for(p=q,o=1;o<e.length;++o){n=e[o]
if(typeof n=="string"){m=j[n]
l=n
n=m}else l=""
k=d[o]
if(k!=null){if(r)n=A.iI(l,n,h,g)
t[k]=n}if(o===f)p=n}t.$C=p
t.$R=a1.rC
t.$D=a1.dV
return s},
kH(a,b,c){if(typeof a=="number")return a
if(typeof a=="string"){if(b)throw A.a("Cannot compute signature for static tearoff.")
return function(d,e){return function(){return e(this,d)}}(a,A.kE)}throw A.a("Error in functionType of tearoff")},
kI(a,b,c,d){var t=A.iH
switch(b?-1:a){case 0:return function(e,f){return function(){return f(this)[e]()}}(c,t)
case 1:return function(e,f){return function(g){return f(this)[e](g)}}(c,t)
case 2:return function(e,f){return function(g,h){return f(this)[e](g,h)}}(c,t)
case 3:return function(e,f){return function(g,h,i){return f(this)[e](g,h,i)}}(c,t)
case 4:return function(e,f){return function(g,h,i,j){return f(this)[e](g,h,i,j)}}(c,t)
case 5:return function(e,f){return function(g,h,i,j,k){return f(this)[e](g,h,i,j,k)}}(c,t)
default:return function(e,f){return function(){return e.apply(f(this),arguments)}}(d,t)}},
iI(a,b,c,d){if(c)return A.kK(a,b,d)
return A.kI(b.length,d,a,b)},
kJ(a,b,c,d){var t=A.iH,s=A.kF
switch(b?-1:a){case 0:throw A.a(new A.dQ("Intercepted function with no arguments."))
case 1:return function(e,f,g){return function(){return f(this)[e](g(this))}}(c,s,t)
case 2:return function(e,f,g){return function(h){return f(this)[e](g(this),h)}}(c,s,t)
case 3:return function(e,f,g){return function(h,i){return f(this)[e](g(this),h,i)}}(c,s,t)
case 4:return function(e,f,g){return function(h,i,j){return f(this)[e](g(this),h,i,j)}}(c,s,t)
case 5:return function(e,f,g){return function(h,i,j,k){return f(this)[e](g(this),h,i,j,k)}}(c,s,t)
case 6:return function(e,f,g){return function(h,i,j,k,l){return f(this)[e](g(this),h,i,j,k,l)}}(c,s,t)
default:return function(e,f,g){return function(){var r=[g(this)]
Array.prototype.push.apply(r,arguments)
return e.apply(f(this),r)}}(d,s,t)}},
kK(a,b,c){var t,s
if($.iF==null)$.iF=A.iE("interceptor")
if($.iG==null)$.iG=A.iE("receiver")
t=b.length
s=A.kJ(t,c,a,b)
return s},
ie(a){return A.kL(a)},
kE(a,b){return A.dh(v.typeUniverse,A.c4(a.a),b)},
iH(a){return a.a},
kF(a){return a.b},
iE(a){var t,s,r,q=new A.c9("receiver","interceptor"),p=Object.getOwnPropertyNames(q)
p.$flags=1
t=p
for(p=t.length,s=0;s<p;++s){r=t[s]
if(q[r]===a)return r}throw A.a(A.bo("Field name "+a+" not found."))},
hj(a){return v.getIsolateTag(a)},
nQ(a,b,c){Object.defineProperty(a,b,{value:c,enumerable:false,writable:true,configurable:true})},
mZ(a){var t,s,r,q,p,o=A.w($.jL.$1(a)),n=$.hd[o]
if(n!=null){Object.defineProperty(a,v.dispatchPropertyName,{value:n,enumerable:false,writable:true,configurable:true})
return n.i}t=$.hp[o]
if(t!=null)return t
s=v.interceptorsByTag[o]
if(s==null){r=A.aO($.jF.$2(a,o))
if(r!=null){n=$.hd[r]
if(n!=null){Object.defineProperty(a,v.dispatchPropertyName,{value:n,enumerable:false,writable:true,configurable:true})
return n.i}t=$.hp[r]
if(t!=null)return t
s=v.interceptorsByTag[r]
o=r}}if(s==null)return null
t=s.prototype
q=o[0]
if(q==="!"){n=A.hr(t)
$.hd[o]=n
Object.defineProperty(a,v.dispatchPropertyName,{value:n,enumerable:false,writable:true,configurable:true})
return n.i}if(q==="~"){$.hp[o]=t
return t}if(q==="-"){p=A.hr(t)
Object.defineProperty(Object.getPrototypeOf(a),v.dispatchPropertyName,{value:p,enumerable:false,writable:true,configurable:true})
return p.i}if(q==="+")return A.jO(a,t)
if(q==="*")throw A.a(A.j3(o))
if(v.leafTags[o]===true){p=A.hr(t)
Object.defineProperty(Object.getPrototypeOf(a),v.dispatchPropertyName,{value:p,enumerable:false,writable:true,configurable:true})
return p.i}else return A.jO(a,t)},
jO(a,b){var t=Object.getPrototypeOf(a)
Object.defineProperty(t,v.dispatchPropertyName,{value:J.il(b,t,null,null),enumerable:false,writable:true,configurable:true})
return b},
hr(a){return J.il(a,!1,null,!!a.$icH)},
n0(a,b,c){var t=b.prototype
if(v.leafTags[a]===true)return A.hr(t)
else return J.il(t,c,null,null)},
mU(){if(!0===$.ij)return
$.ij=!0
A.mV()},
mV(){var t,s,r,q,p,o,n,m
$.hd=Object.create(null)
$.hp=Object.create(null)
A.mT()
t=v.interceptorsByTag
s=Object.getOwnPropertyNames(t)
if(typeof window!="undefined"){window
r=function(){}
for(q=0;q<s.length;++q){p=s[q]
o=$.jQ.$1(p)
if(o!=null){n=A.n0(p,t[p],o)
if(n!=null){Object.defineProperty(o,v.dispatchPropertyName,{value:n,enumerable:false,writable:true,configurable:true})
r.prototype=o}}}}for(q=0;q<s.length;++q){p=s[q]
if(/^[A-Za-z_]/.test(p)){m=t[p]
t["!"+p]=m
t["~"+p]=m
t["-"+p]=m
t["+"+p]=m
t["*"+p]=m}}},
mT(){var t,s,r,q,p,o,n=B.ak()
n=A.cx(B.al,A.cx(B.am,A.cx(B.L,A.cx(B.L,A.cx(B.an,A.cx(B.ao,A.cx(B.ap(B.K),n)))))))
if(typeof dartNativeDispatchHooksTransformer!="undefined"){t=dartNativeDispatchHooksTransformer
if(typeof t=="function")t=[t]
if(Array.isArray(t))for(s=0;s<t.length;++s){r=t[s]
if(typeof r=="function")n=r(n)||n}}q=n.getTag
p=n.getUnknownTag
o=n.prototypeForTag
$.jL=new A.hm(q)
$.jF=new A.hn(p)
$.jQ=new A.ho(o)},
cx(a,b){return a(b)||b},
mF(a,b){var t=b.length,s=v.rttc[""+t+";"+a]
if(s==null)return null
if(t===0)return s
if(t===s.length)return s.apply(null,b)
return s(b)},
iO(a,b,c,d,e,f){var t=b?"m":"",s=c?"":"i",r=d?"u":"",q=e?"s":"",p=function(g,h){try{return new RegExp(g,h)}catch(o){return o}}(a,t+s+r+q+f)
if(p instanceof RegExp)return p
throw A.a(A.hH("Illegal RegExp pattern ("+String(p)+")",a))},
n3(a,b,c){var t
if(typeof b=="string")return a.indexOf(b,c)>=0
else if(b instanceof A.bI){t=B.c.V(a,c)
return b.b.test(t)}else return!J.iB(b,B.c.V(a,c)).ga0(0)},
ih(a){if(a.indexOf("$",0)>=0)return a.replace(/\$/g,"$$$$")
return a},
n7(a,b,c,d){var t=b.ca(a,d)
if(t==null)return a
return A.iq(a,t.b.index,t.gaP(),c)},
jR(a){if(/[[\]{}()*+?.\\^$|]/.test(a))return a.replace(/[[\]{}()*+?.\\^$|]/g,"\\$&")
return a},
h(a,b,c){var t
if(typeof b=="string")return A.n6(a,b,c)
if(b instanceof A.bI){t=b.gcl()
t.lastIndex=0
return a.replace(t,A.ih(c))}return A.n5(a,b,c)},
n5(a,b,c){var t,s,r,q
for(t=J.iB(b,a),t=t.gv(t),s=0,r="";t.m();){q=t.gq()
r=r+a.substring(s,q.gbs())+c
s=q.gaP()}t=r+a.substring(s)
return t.charCodeAt(0)==0?t:t},
n6(a,b,c){var t,s,r
if(b===""){if(a==="")return c
t=a.length
for(s=c,r=0;r<t;++r)s=s+a[r]+c
return s.charCodeAt(0)==0?s:s}if(a.indexOf(b,0)<0)return a
if(a.length<500||c.indexOf("$",0)>=0)return a.split(b).join(c)
return a.replace(new RegExp(A.jR(b),"g"),A.ih(c))},
jE(a){return a},
n4(a,b,c,d){var t,s,r,q,p,o,n
for(t=b.b4(0,a),t=new A.cr(t.a,t.b,t.c),s=u.e,r=0,q="";t.m();){p=t.d
if(p==null)p=s.a(p)
o=p.b
n=o.index
q=q+A.l(A.jE(B.c.a8(a,r,n)))+A.l(c.$1(p))
r=n+o[0].length}t=q+A.l(A.jE(B.c.V(a,r)))
return t.charCodeAt(0)==0?t:t},
n8(a,b,c,d){var t,s,r,q,p,o
if(typeof b=="string"){t=a.indexOf(b,d)
if(t<0)return a
return A.iq(a,t,t+b.length,c)}if(b instanceof A.bI)return d===0?a.replace(b.b,A.ih(c)):A.n7(a,b,c,d)
s=J.ku(b,a,d)
r=s.gv(s)
if(!r.m())return a
q=r.gq()
s=q.gbs()
p=q.gaP()
o=A.hT(s,p,a.length)
return A.iq(a,s,o,c)},
iq(a,b,c,d){return a.substring(0,b)+d+a.substring(c)},
aa:function aa(a,b){this.a=a
this.b=b},
cu:function cu(a,b){this.a=a
this.b=b},
c0:function c0(a,b){this.a=a
this.b=b},
bx:function bx(a,b,c){this.a=a
this.b=b
this.c=c},
db:function db(a,b,c){this.a=a
this.b=b
this.c=c},
cC:function cC(){},
C:function C(a,b,c){this.a=a
this.b=b
this.$ti=c},
bX:function bX(a,b){this.a=a
this.$ti=b},
bi:function bi(a,b,c){var _=this
_.a=a
_.b=b
_.c=0
_.d=null
_.$ti=c},
cc:function cc(){},
m:function m(a,b,c){this.a=a
this.b=b
this.$ti=c},
cf:function cf(a,b){this.a=a
this.$ti=b},
cY:function cY(){},
fa:function fa(a,b,c,d,e,f){var _=this
_.a=a
_.b=b
_.c=c
_.d=d
_.e=e
_.f=f},
cT:function cT(){},
dD:function dD(a,b,c){this.a=a
this.b=b
this.c=c},
dX:function dX(a){this.a=a},
eH:function eH(a){this.a=a},
bp:function bp(){},
dp:function dp(){},
dq:function dq(){},
dU:function dU(){},
dS:function dS(){},
c9:function c9(a,b){this.a=a
this.b=b},
dQ:function dQ(a){this.a=a},
aJ:function aJ(a){var _=this
_.a=0
_.f=_.e=_.d=_.c=_.b=null
_.r=0
_.$ti=a},
eA:function eA(a){this.a=a},
eC:function eC(a,b){var _=this
_.a=a
_.b=b
_.d=_.c=null},
O:function O(a,b){this.a=a
this.$ti=b},
b6:function b6(a,b,c,d){var _=this
_.a=a
_.b=b
_.c=c
_.d=null
_.$ti=d},
ad:function ad(a,b){this.a=a
this.$ti=b},
P:function P(a,b,c,d){var _=this
_.a=a
_.b=b
_.c=c
_.d=null
_.$ti=d},
a7:function a7(a,b){this.a=a
this.$ti=b},
b5:function b5(a,b,c,d){var _=this
_.a=a
_.b=b
_.c=c
_.d=null
_.$ti=d},
cJ:function cJ(a){var _=this
_.a=0
_.f=_.e=_.d=_.c=_.b=null
_.r=0
_.$ti=a},
hm:function hm(a){this.a=a},
hn:function hn(a){this.a=a},
ho:function ho(a){this.a=a},
aw:function aw(){},
bw:function bw(){},
c_:function c_(){},
bI:function bI(a,b){var _=this
_.a=a
_.b=b
_.e=_.d=_.c=null},
d8:function d8(a){this.b=a},
dY:function dY(a,b,c){this.a=a
this.b=b
this.c=c},
cr:function cr(a,b,c){var _=this
_.a=a
_.b=b
_.c=c
_.d=null},
dT:function dT(a,b){this.a=a
this.c=b},
e4:function e4(a,b,c){this.a=a
this.b=b
this.c=c},
e5:function e5(a,b,c){var _=this
_.a=a
_.b=b
_.c=c
_.d=null},
n9(a){throw A.ab(A.iP(a),new Error())},
cA(){throw A.ab(A.iP(""),new Error())},
fi(a){var t=new A.fh(a)
return t.b=t},
fh:function fh(a){this.a=a
this.b=null},
l4(a,b,c){var t=new DataView(a,b)
return t},
l5(a){return new Uint16Array(a)},
l6(a){return new Uint8Array(a)},
lX(a,b,c){var t
if(!(a>>>0!==a))t=b>>>0!==b||a>b||b>c
else t=!0
if(t)throw A.a(A.mI(a,b,c))
return b},
bM:function bM(){},
cQ:function cQ(){},
fX:function fX(a){this.a=a},
dF:function dF(){},
cl:function cl(){},
cP:function cP(){},
dG:function dG(){},
cR:function cR(){},
d9:function d9(){},
da:function da(){},
hV(a,b){var t=b.c
return t==null?b.c=A.df(a,"iK",[b.x]):t},
iZ(a){var t=a.w
if(t===6||t===7)return A.iZ(a.x)
return t===11||t===12},
le(a){return a.as},
ai(a){return A.fW(v.typeUniverse,a,!1)},
c3(a0,a1,a2,a3){var t,s,r,q,p,o,n,m,l,k,j,i,h,g,f,e,d,c,b,a=a1.w
switch(a){case 5:case 1:case 2:case 3:case 4:return a1
case 6:t=a1.x
s=A.c3(a0,t,a2,a3)
if(s===t)return a1
return A.jj(a0,s,!0)
case 7:t=a1.x
s=A.c3(a0,t,a2,a3)
if(s===t)return a1
return A.ji(a0,s,!0)
case 8:r=a1.y
q=A.cv(a0,r,a2,a3)
if(q===r)return a1
return A.df(a0,a1.x,q)
case 9:p=a1.x
o=A.c3(a0,p,a2,a3)
n=a1.y
m=A.cv(a0,n,a2,a3)
if(o===p&&m===n)return a1
return A.i8(a0,o,m)
case 10:l=a1.x
k=a1.y
j=A.cv(a0,k,a2,a3)
if(j===k)return a1
return A.jk(a0,l,j)
case 11:i=a1.x
h=A.c3(a0,i,a2,a3)
g=a1.y
f=A.mt(a0,g,a2,a3)
if(h===i&&f===g)return a1
return A.jh(a0,h,f)
case 12:e=a1.y
a3+=e.length
d=A.cv(a0,e,a2,a3)
p=a1.x
o=A.c3(a0,p,a2,a3)
if(d===e&&o===p)return a1
return A.i9(a0,o,d,!0)
case 13:c=a1.x
if(c<a3)return a1
b=a2[c-a3]
if(b==null)return a1
return b
default:throw A.a(A.dn("Attempted to substitute unexpected RTI kind "+a))}},
cv(a,b,c,d){var t,s,r,q,p=b.length,o=A.fZ(p)
for(t=!1,s=0;s<p;++s){r=b[s]
q=A.c3(a,r,c,d)
if(q!==r)t=!0
o[s]=q}return t?o:b},
mu(a,b,c,d){var t,s,r,q,p,o,n=b.length,m=A.fZ(n)
for(t=!1,s=0;s<n;s+=3){r=b[s]
q=b[s+1]
p=b[s+2]
o=A.c3(a,p,c,d)
if(o!==p)t=!0
m.splice(s,3,r,q,o)}return t?m:b},
mt(a,b,c,d){var t,s=b.a,r=A.cv(a,s,c,d),q=b.b,p=A.cv(a,q,c,d),o=b.c,n=A.mu(a,o,c,d)
if(r===s&&p===q&&n===o)return b
t=new A.e2()
t.a=r
t.b=p
t.c=n
return t},
e(a,b){a[v.arrayRti]=b
return a},
ig(a){var t=a.$S
if(t!=null){if(typeof t=="number")return A.mQ(t)
return a.$S()}return null},
mW(a,b){var t
if(A.iZ(b))if(a instanceof A.bp){t=A.ig(a)
if(t!=null)return t}return A.c4(a)},
c4(a){if(a instanceof A.t)return A.v(a)
if(Array.isArray(a))return A.J(a)
return A.ia(J.bz(a))},
J(a){var t=a[v.arrayRti],s=u.o
if(t==null)return s
if(t.constructor!==s.constructor)return s
return t},
v(a){var t=a.$ti
return t!=null?t:A.ia(a)},
ia(a){var t=a.constructor,s=t.$ccache
if(s!=null)return s
return A.m8(a,t)},
m8(a,b){var t=a instanceof A.bp?Object.getPrototypeOf(Object.getPrototypeOf(a)).constructor:b,s=A.lN(v.typeUniverse,t.name)
b.$ccache=s
return s},
mQ(a){var t,s=v.types,r=s[a]
if(typeof r=="string"){t=A.fW(v.typeUniverse,r,!1)
s[a]=t
return t}return r},
mP(a){return A.aZ(A.v(a))},
ib(a){var t
if(a instanceof A.aw)return a.ce()
t=a instanceof A.bp?A.ig(a):null
if(t!=null)return t
if(u.dm.b(a))return J.iC(a).a
if(Array.isArray(a))return A.J(a)
return A.c4(a)},
aZ(a){var t=a.r
return t==null?a.r=new A.e8(a):t},
mJ(a,b){var t,s,r=b,q=r.length
if(q===0)return u.bQ
if(0>=q)return A.b(r,0)
t=A.dh(v.typeUniverse,A.ib(r[0]),"@<0>")
for(s=1;s<q;++s){if(!(s<r.length))return A.b(r,s)
t=A.jm(v.typeUniverse,t,A.ib(r[s]))}return A.dh(v.typeUniverse,t,a)},
dk(a){return A.aZ(A.fW(v.typeUniverse,a,!1))},
m7(a){var t=this
t.b=A.ms(t)
return t.b(a)},
ms(a){var t,s,r,q,p
if(a===u.K)return A.mg
if(A.c5(a))return A.mk
t=a.w
if(t===6)return A.m3
if(t===1)return A.jz
if(t===7)return A.mb
s=A.mr(a)
if(s!=null)return s
if(t===8){r=a.x
if(a.y.every(A.c5)){a.f="$i"+r
if(r==="Q")return A.me
if(a===u.m)return A.md
return A.mj}}else if(t===10){q=A.mF(a.x,a.y)
p=q==null?A.jz:q
return p==null?A.h_(p):p}return A.m1},
mr(a){if(a.w===8){if(a===u.S)return A.c2
if(a===u.i||a===u.p)return A.mf
if(a===u.N)return A.mi
if(a===u.y)return A.a5}return null},
m6(a){var t=this,s=A.m0
if(A.c5(t))s=A.lV
else if(t===u.K)s=A.h_
else if(A.cz(t)){s=A.m2
if(t===u.gs)s=A.jp
else if(t===u.u)s=A.aO
else if(t===u.fQ)s=A.lQ
else if(t===u.cg)s=A.jr
else if(t===u.cD)s=A.lS
else if(t===u.an)s=A.lU}else if(t===u.S)s=A.c1
else if(t===u.N)s=A.w
else if(t===u.y)s=A.lP
else if(t===u.p)s=A.jq
else if(t===u.i)s=A.lR
else if(t===u.m)s=A.lT
t.a=s
return t.a(a)},
m1(a){var t=this
if(a==null)return A.cz(t)
return A.mY(v.typeUniverse,A.mW(a,t),t)},
m3(a){if(a==null)return!0
return this.x.b(a)},
mj(a){var t,s=this
if(a==null)return A.cz(s)
t=s.f
if(a instanceof A.t)return!!a[t]
return!!J.bz(a)[t]},
me(a){var t,s=this
if(a==null)return A.cz(s)
if(typeof a!="object")return!1
if(Array.isArray(a))return!0
t=s.f
if(a instanceof A.t)return!!a[t]
return!!J.bz(a)[t]},
md(a){var t=this
if(a==null)return!1
if(typeof a=="object"){if(a instanceof A.t)return!!a[t.f]
return!0}if(typeof a=="function")return!0
return!1},
jy(a){if(typeof a=="object"){if(a instanceof A.t)return u.m.b(a)
return!0}if(typeof a=="function")return!0
return!1},
m0(a){var t=this
if(a==null){if(A.cz(t))return a}else if(t.b(a))return a
throw A.ab(A.ju(a,t),new Error())},
m2(a){var t=this
if(a==null||t.b(a))return a
throw A.ab(A.ju(a,t),new Error())},
ju(a,b){return new A.dd("TypeError: "+A.jc(a,A.ax(b,null)))},
jc(a,b){return A.eu(a)+": type '"+A.ax(A.ib(a),null)+"' is not a subtype of type '"+b+"'"},
aE(a,b){return new A.dd("TypeError: "+A.jc(a,b))},
mb(a){var t=this
return t.x.b(a)||A.hV(v.typeUniverse,t).b(a)},
mg(a){return a!=null},
h_(a){if(a!=null)return a
throw A.ab(A.aE(a,"Object"),new Error())},
mk(a){return!0},
lV(a){return a},
jz(a){return!1},
a5(a){return!0===a||!1===a},
lP(a){if(!0===a)return!0
if(!1===a)return!1
throw A.ab(A.aE(a,"bool"),new Error())},
lQ(a){if(!0===a)return!0
if(!1===a)return!1
if(a==null)return a
throw A.ab(A.aE(a,"bool?"),new Error())},
lR(a){if(typeof a=="number")return a
throw A.ab(A.aE(a,"double"),new Error())},
lS(a){if(typeof a=="number")return a
if(a==null)return a
throw A.ab(A.aE(a,"double?"),new Error())},
c2(a){return typeof a=="number"&&Math.floor(a)===a},
c1(a){if(typeof a=="number"&&Math.floor(a)===a)return a
throw A.ab(A.aE(a,"int"),new Error())},
jp(a){if(typeof a=="number"&&Math.floor(a)===a)return a
if(a==null)return a
throw A.ab(A.aE(a,"int?"),new Error())},
mf(a){return typeof a=="number"},
jq(a){if(typeof a=="number")return a
throw A.ab(A.aE(a,"num"),new Error())},
jr(a){if(typeof a=="number")return a
if(a==null)return a
throw A.ab(A.aE(a,"num?"),new Error())},
mi(a){return typeof a=="string"},
w(a){if(typeof a=="string")return a
throw A.ab(A.aE(a,"String"),new Error())},
aO(a){if(typeof a=="string")return a
if(a==null)return a
throw A.ab(A.aE(a,"String?"),new Error())},
lT(a){if(A.jy(a))return a
throw A.ab(A.aE(a,"JSObject"),new Error())},
lU(a){if(a==null)return a
if(A.jy(a))return a
throw A.ab(A.aE(a,"JSObject?"),new Error())},
jD(a,b){var t,s,r
for(t="",s="",r=0;r<a.length;++r,s=", ")t+=s+A.ax(a[r],b)
return t},
mo(a,b){var t,s,r,q,p,o,n=a.x,m=a.y
if(""===n)return"("+A.jD(m,b)+")"
t=m.length
s=n.split(",")
r=s.length-t
for(q="(",p="",o=0;o<t;++o,p=", "){q+=p
if(r===0)q+="{"
q+=A.ax(m[o],b)
if(r>=0)q+=" "+s[r];++r}return q+"})"},
jw(a2,a3,a4){var t,s,r,q,p,o,n,m,l,k,j,i,h,g,f,e,d,c,b,a,a0=", ",a1=null
if(a4!=null){t=a4.length
if(a3==null)a3=A.e([],u.s)
else a1=a3.length
s=a3.length
for(r=t;r>0;--r)B.a.j(a3,"T"+(s+r))
for(q=u.X,p="<",o="",r=0;r<t;++r,o=a0){n=a3.length
m=n-1-r
if(!(m>=0))return A.b(a3,m)
p=p+o+a3[m]
l=a4[r]
k=l.w
if(!(k===2||k===3||k===4||k===5||l===q))p+=" extends "+A.ax(l,a3)}p+=">"}else p=""
q=a2.x
j=a2.y
i=j.a
h=i.length
g=j.b
f=g.length
e=j.c
d=e.length
c=A.ax(q,a3)
for(b="",a="",r=0;r<h;++r,a=a0)b+=a+A.ax(i[r],a3)
if(f>0){b+=a+"["
for(a="",r=0;r<f;++r,a=a0)b+=a+A.ax(g[r],a3)
b+="]"}if(d>0){b+=a+"{"
for(a="",r=0;r<d;r+=3,a=a0){b+=a
if(e[r+1])b+="required "
b+=A.ax(e[r+2],a3)+" "+e[r]}b+="}"}if(a1!=null){a3.toString
a3.length=a1}return p+"("+b+") => "+c},
ax(a,b){var t,s,r,q,p,o,n,m=a.w
if(m===5)return"erased"
if(m===2)return"dynamic"
if(m===3)return"void"
if(m===1)return"Never"
if(m===4)return"any"
if(m===6){t=a.x
s=A.ax(t,b)
r=t.w
return(r===11||r===12?"("+s+")":s)+"?"}if(m===7)return"FutureOr<"+A.ax(a.x,b)+">"
if(m===8){q=A.mx(a.x)
p=a.y
return p.length>0?q+("<"+A.jD(p,b)+">"):q}if(m===10)return A.mo(a,b)
if(m===11)return A.jw(a,b,null)
if(m===12)return A.jw(a.x,b,a.y)
if(m===13){o=a.x
n=b.length
o=n-1-o
if(!(o>=0&&o<n))return A.b(b,o)
return b[o]}return"?"},
mx(a){var t=A.jY(a)
if(t!=null)return t
return"minified:"+a},
lO(a,b){var t=a.tR[b]
while(typeof t=="string")t=a.tR[t]
return t},
lN(a,b){var t,s,r,q,p,o=a.eT,n=o[b]
if(n==null)return A.fW(a,b,!1)
else if(typeof n=="number"){t=n
s=A.dg(a,5,"#")
r=A.fZ(t)
for(q=0;q<t;++q)r[q]=s
p=A.df(a,b,r)
o[b]=p
return p}else return n},
lM(a,b){return A.jn(a.tR,b)},
lL(a,b){return A.jn(a.eT,b)},
fW(a,b,c){var t,s=a.eC,r=s.get(b)
if(r!=null)return r
t=A.jl(a,null,b,!1)
s.set(b,t)
return t},
dh(a,b,c){var t,s,r=b.z
if(r==null)r=b.z=new Map()
t=r.get(c)
if(t!=null)return t
s=A.jl(a,b,c,!0)
r.set(c,s)
return s},
jm(a,b,c){var t,s,r,q=b.Q
if(q==null)q=b.Q=new Map()
t=c.as
s=q.get(t)
if(s!=null)return s
r=A.i8(a,b,c.w===9?c.y:[c])
q.set(t,r)
return r},
jl(a,b,c,d){return A.lA(A.lu(a,b,c,d))},
by(a,b){b.a=A.m6
b.b=A.m7
return b},
dg(a,b,c){var t,s,r=a.eC.get(c)
if(r!=null)return r
t=new A.aM(null,null)
t.w=b
t.as=c
s=A.by(a,t)
a.eC.set(c,s)
return s},
jj(a,b,c){var t,s=b.as+"?",r=a.eC.get(s)
if(r!=null)return r
t=A.lJ(a,b,s,c)
a.eC.set(s,t)
return t},
lJ(a,b,c,d){var t,s,r
if(d){t=b.w
s=!0
if(!A.c5(b))if(!(b===u.P||b===u.v))if(t!==6)s=t===7&&A.cz(b.x)
if(s)return b
else if(t===1)return u.P}r=new A.aM(null,null)
r.w=6
r.x=b
r.as=c
return A.by(a,r)},
ji(a,b,c){var t,s=b.as+"/",r=a.eC.get(s)
if(r!=null)return r
t=A.lH(a,b,s,c)
a.eC.set(s,t)
return t},
lH(a,b,c,d){var t,s
if(d){t=b.w
if(A.c5(b)||b===u.K)return b
else if(t===1)return A.df(a,"iK",[b])
else if(b===u.P||b===u.v)return u.eH}s=new A.aM(null,null)
s.w=7
s.x=b
s.as=c
return A.by(a,s)},
lK(a,b){var t,s,r=""+b+"^",q=a.eC.get(r)
if(q!=null)return q
t=new A.aM(null,null)
t.w=13
t.x=b
t.as=r
s=A.by(a,t)
a.eC.set(r,s)
return s},
de(a){var t,s,r,q=a.length
for(t="",s="",r=0;r<q;++r,s=",")t+=s+a[r].as
return t},
lG(a){var t,s,r,q,p,o=a.length
for(t="",s="",r=0;r<o;r+=3,s=","){q=a[r]
p=a[r+1]?"!":":"
t+=s+q+p+a[r+2].as}return t},
df(a,b,c){var t,s,r,q=b
if(c.length>0)q+="<"+A.de(c)+">"
t=a.eC.get(q)
if(t!=null)return t
s=new A.aM(null,null)
s.w=8
s.x=b
s.y=c
if(c.length>0)s.c=c[0]
s.as=q
r=A.by(a,s)
a.eC.set(q,r)
return r},
i8(a,b,c){var t,s,r,q,p,o
if(b.w===9){t=b.x
s=b.y.concat(c)}else{s=c
t=b}r=t.as+(";<"+A.de(s)+">")
q=a.eC.get(r)
if(q!=null)return q
p=new A.aM(null,null)
p.w=9
p.x=t
p.y=s
p.as=r
o=A.by(a,p)
a.eC.set(r,o)
return o},
jk(a,b,c){var t,s,r="+"+(b+"("+A.de(c)+")"),q=a.eC.get(r)
if(q!=null)return q
t=new A.aM(null,null)
t.w=10
t.x=b
t.y=c
t.as=r
s=A.by(a,t)
a.eC.set(r,s)
return s},
jh(a,b,c){var t,s,r,q,p,o=b.as,n=c.a,m=n.length,l=c.b,k=l.length,j=c.c,i=j.length,h="("+A.de(n)
if(k>0){t=m>0?",":""
h+=t+"["+A.de(l)+"]"}if(i>0){t=m>0?",":""
h+=t+"{"+A.lG(j)+"}"}s=o+(h+")")
r=a.eC.get(s)
if(r!=null)return r
q=new A.aM(null,null)
q.w=11
q.x=b
q.y=c
q.as=s
p=A.by(a,q)
a.eC.set(s,p)
return p},
i9(a,b,c,d){var t,s=b.as+("<"+A.de(c)+">"),r=a.eC.get(s)
if(r!=null)return r
t=A.lI(a,b,c,s,d)
a.eC.set(s,t)
return t},
lI(a,b,c,d,e){var t,s,r,q,p,o,n,m
if(e){t=c.length
s=A.fZ(t)
for(r=0,q=0;q<t;++q){p=c[q]
if(p.w===1){s[q]=p;++r}}if(r>0){o=A.c3(a,b,s,0)
n=A.cv(a,c,s,0)
return A.i9(a,o,n,c!==n)}}m=new A.aM(null,null)
m.w=12
m.x=b
m.y=c
m.as=d
return A.by(a,m)},
lu(a,b,c,d){return{u:a,e:b,r:c,s:[],p:0,n:d}},
lA(a){var t,s,r,q,p,o,n,m=a.r,l=a.s
for(t=m.length,s=0;s<t;){r=m.charCodeAt(s)
if(r>=48&&r<=57)s=A.lw(s+1,r,m,l)
else if((((r|32)>>>0)-97&65535)<26||r===95||r===36||r===124)s=A.je(a,s,m,l,!1)
else if(r===46)s=A.je(a,s,m,l,!0)
else{++s
switch(r){case 44:break
case 58:l.push(!1)
break
case 33:l.push(!0)
break
case 59:l.push(A.bZ(a.u,a.e,l.pop()))
break
case 94:l.push(A.lK(a.u,l.pop()))
break
case 35:l.push(A.dg(a.u,5,"#"))
break
case 64:l.push(A.dg(a.u,2,"@"))
break
case 126:l.push(A.dg(a.u,3,"~"))
break
case 60:l.push(a.p)
a.p=l.length
break
case 62:A.ly(a,l)
break
case 38:A.lx(a,l)
break
case 63:q=a.u
l.push(A.jj(q,A.bZ(q,a.e,l.pop()),a.n))
break
case 47:q=a.u
l.push(A.ji(q,A.bZ(q,a.e,l.pop()),a.n))
break
case 40:l.push(-3)
l.push(a.p)
a.p=l.length
break
case 41:A.lv(a,l)
break
case 91:l.push(a.p)
a.p=l.length
break
case 93:p=l.splice(a.p)
A.jf(a.u,a.e,p)
a.p=l.pop()
l.push(p)
l.push(-1)
break
case 123:l.push(a.p)
a.p=l.length
break
case 125:p=l.splice(a.p)
A.lB(a.u,a.e,p)
a.p=l.pop()
l.push(p)
l.push(-2)
break
case 43:o=m.indexOf("(",s)
l.push(m.substring(s,o))
l.push(-4)
l.push(a.p)
a.p=l.length
s=o+1
break
default:throw"Bad character "+r}}}n=l.pop()
return A.bZ(a.u,a.e,n)},
lw(a,b,c,d){var t,s,r=b-48
for(t=c.length;a<t;++a){s=c.charCodeAt(a)
if(!(s>=48&&s<=57))break
r=r*10+(s-48)}d.push(r)
return a},
je(a,b,c,d,e){var t,s,r,q,p,o,n=b+1
for(t=c.length;n<t;++n){s=c.charCodeAt(n)
if(s===46){if(e)break
e=!0}else{if(!((((s|32)>>>0)-97&65535)<26||s===95||s===36||s===124))r=s>=48&&s<=57
else r=!0
if(!r)break}}q=c.substring(b,n)
if(e){t=a.u
p=a.e
if(p.w===9)p=p.x
o=A.lO(t,p.x)[q]
if(o==null)A.K('No "'+q+'" in "'+A.le(p)+'"')
d.push(A.dh(t,p,o))}else d.push(q)
return n},
ly(a,b){var t,s=a.u,r=A.jd(a,b),q=b.pop()
if(typeof q=="string")b.push(A.df(s,q,r))
else{t=A.bZ(s,a.e,q)
switch(t.w){case 11:b.push(A.i9(s,t,r,a.n))
break
default:b.push(A.i8(s,t,r))
break}}},
lv(a,b){var t,s,r,q=a.u,p=b.pop(),o=null,n=null
if(typeof p=="number")switch(p){case-1:o=b.pop()
break
case-2:n=b.pop()
break
default:b.push(p)
break}else b.push(p)
t=A.jd(a,b)
p=b.pop()
switch(p){case-3:p=b.pop()
if(o==null)o=q.sEA
if(n==null)n=q.sEA
s=A.bZ(q,a.e,p)
r=new A.e2()
r.a=t
r.b=o
r.c=n
b.push(A.jh(q,s,r))
return
case-4:b.push(A.jk(q,b.pop(),t))
return
default:throw A.a(A.dn("Unexpected state under `()`: "+A.l(p)))}},
lx(a,b){var t=b.pop()
if(0===t){b.push(A.dg(a.u,1,"0&"))
return}if(1===t){b.push(A.dg(a.u,4,"1&"))
return}throw A.a(A.dn("Unexpected extended operation "+A.l(t)))},
jd(a,b){var t=b.splice(a.p)
A.jf(a.u,a.e,t)
a.p=b.pop()
return t},
bZ(a,b,c){if(typeof c=="string")return A.df(a,c,a.sEA)
else if(typeof c=="number"){b.toString
return A.lz(a,b,c)}else return c},
jf(a,b,c){var t,s=c.length
for(t=0;t<s;++t)c[t]=A.bZ(a,b,c[t])},
lB(a,b,c){var t,s=c.length
for(t=2;t<s;t+=3)c[t]=A.bZ(a,b,c[t])},
lz(a,b,c){var t,s,r=b.w
if(r===9){if(c===0)return b.x
t=b.y
s=t.length
if(c<=s)return t[c-1]
c-=s
b=b.x
r=b.w}else if(c===0)return b
if(r!==8)throw A.a(A.dn("Indexed base must be an interface type"))
t=b.y
if(c<=t.length)return t[c-1]
throw A.a(A.dn("Bad index "+c+" for "+b.p(0)))},
mY(a,b,c){var t,s=b.d
if(s==null)s=b.d=new Map()
t=s.get(c)
if(t==null){t=A.a6(a,b,null,c,null)
s.set(c,t)}return t},
a6(a,b,c,d,e){var t,s,r,q,p,o,n,m,l,k,j
if(b===d)return!0
if(A.c5(d))return!0
t=b.w
if(t===4)return!0
if(A.c5(b))return!1
if(b.w===1)return!0
s=t===13
if(s)if(A.a6(a,c[b.x],c,d,e))return!0
r=d.w
q=u.P
if(b===q||b===u.v){if(r===7)return A.a6(a,b,c,d.x,e)
return d===q||d===u.v||r===6}if(d===u.K){if(t===7)return A.a6(a,b.x,c,d,e)
return t!==6}if(t===7){if(!A.a6(a,b.x,c,d,e))return!1
return A.a6(a,A.hV(a,b),c,d,e)}if(t===6)return A.a6(a,q,c,d,e)&&A.a6(a,b.x,c,d,e)
if(r===7){if(A.a6(a,b,c,d.x,e))return!0
return A.a6(a,b,c,A.hV(a,d),e)}if(r===6)return A.a6(a,b,c,q,e)||A.a6(a,b,c,d.x,e)
if(s)return!1
q=t!==11
if((!q||t===12)&&d===u.Z)return!0
p=t===10
if(p&&d===u.gT)return!0
if(r===12){if(b===u.Q)return!0
if(t!==12)return!1
o=b.y
n=d.y
m=o.length
if(m!==n.length)return!1
c=c==null?o:o.concat(c)
e=e==null?n:n.concat(e)
for(l=0;l<m;++l){k=o[l]
j=n[l]
if(!A.a6(a,k,c,j,e)||!A.a6(a,j,e,k,c))return!1}return A.jx(a,b.x,c,d.x,e)}if(r===11){if(b===u.Q)return!0
if(q)return!1
return A.jx(a,b,c,d,e)}if(t===8){if(r!==8)return!1
return A.mc(a,b,c,d,e)}if(p&&r===10)return A.mh(a,b,c,d,e)
return!1},
jx(a2,a3,a4,a5,a6){var t,s,r,q,p,o,n,m,l,k,j,i,h,g,f,e,d,c,b,a,a0,a1
if(!A.a6(a2,a3.x,a4,a5.x,a6))return!1
t=a3.y
s=a5.y
r=t.a
q=s.a
p=r.length
o=q.length
if(p>o)return!1
n=o-p
m=t.b
l=s.b
k=m.length
j=l.length
if(p+k<o+j)return!1
for(i=0;i<p;++i){h=r[i]
if(!A.a6(a2,q[i],a6,h,a4))return!1}for(i=0;i<n;++i){h=m[i]
if(!A.a6(a2,q[p+i],a6,h,a4))return!1}for(i=0;i<j;++i){h=m[n+i]
if(!A.a6(a2,l[i],a6,h,a4))return!1}g=t.c
f=s.c
e=g.length
d=f.length
for(c=0,b=0;b<d;b+=3){a=f[b]
for(;;){if(c>=e)return!1
a0=g[c]
c+=3
if(a<a0)return!1
a1=g[c-2]
if(a0<a){if(a1)return!1
continue}h=f[b+1]
if(a1&&!h)return!1
h=g[c-1]
if(!A.a6(a2,f[b+2],a6,h,a4))return!1
break}}while(c<e){if(g[c+1])return!1
c+=3}return!0},
mc(a,b,c,d,e){var t,s,r,q,p,o=b.x,n=d.x
while(o!==n){t=a.tR[o]
if(t==null)return!1
if(typeof t=="string"){o=t
continue}s=t[n]
if(s==null)return!1
r=s.length
q=r>0?new Array(r):v.typeUniverse.sEA
for(p=0;p<r;++p)q[p]=A.dh(a,b,s[p])
return A.jo(a,q,null,c,d.y,e)}return A.jo(a,b.y,null,c,d.y,e)},
jo(a,b,c,d,e,f){var t,s=b.length
for(t=0;t<s;++t)if(!A.a6(a,b[t],d,e[t],f))return!1
return!0},
mh(a,b,c,d,e){var t,s=b.y,r=d.y,q=s.length
if(q!==r.length)return!1
if(b.x!==d.x)return!1
for(t=0;t<q;++t)if(!A.a6(a,s[t],c,r[t],e))return!1
return!0},
cz(a){var t=a.w,s=!0
if(!(a===u.P||a===u.v))if(!A.c5(a))if(t!==6)s=t===7&&A.cz(a.x)
return s},
c5(a){var t=a.w
return t===2||t===3||t===4||t===5||a===u.X},
jn(a,b){var t,s,r=Object.keys(b),q=r.length
for(t=0;t<q;++t){s=r[t]
a[s]=b[s]}},
fZ(a){return a>0?new Array(a):v.typeUniverse.sEA},
aM:function aM(a,b){var _=this
_.a=a
_.b=b
_.r=_.f=_.d=_.c=null
_.w=0
_.as=_.Q=_.z=_.y=_.x=null},
e2:function e2(){this.c=this.b=this.a=null},
e8:function e8(a){this.a=a},
e1:function e1(){},
dd:function dd(a){this.a=a},
jg(a,b,c){return 0},
aN:function aN(a,b){var _=this
_.a=a
_.e=_.d=_.c=_.b=null
_.$ti=b},
bk:function bk(a,b){this.a=a
this.$ti=b},
aT(a,b){return new A.aJ(a.k("@<0>").ad(b).k("aJ<1,2>"))},
j(a,b,c){return b.k("@<0>").ad(c).k("hN<1,2>").a(A.mL(a,new A.aJ(b.k("@<0>").ad(c).k("aJ<1,2>"))))},
o(a,b){return new A.aJ(a.k("@<0>").ad(b).k("aJ<1,2>"))},
hO(a){return new A.bj(a.k("bj<0>"))},
a_(a){return new A.bj(a.k("bj<0>"))},
bs(a,b){return b.k("iQ<0>").a(A.mM(a,new A.bj(b.k("bj<0>"))))},
i7(){var t=Object.create(null)
t["<non-identifier-key>"]=t
delete t["<non-identifier-key>"]
return t},
i6(a,b,c){var t=new A.bY(a,b,c.k("bY<0>"))
t.c=a.e
return t},
kV(a,b){var t=J.bB(a.a)
if(new A.bV(t,a.b,a.$ti.k("bV<1>")).m())return t.gq()
return null},
bK(a,b,c){var t=A.aT(b,c)
t.u(0,a)
return t},
l0(a,b){var t,s,r=A.hO(b)
for(t=a.length,s=0;s<a.length;a.length===t||(0,A.i)(a),++s)r.j(0,b.a(a[s]))
return r},
eD(a,b){var t=A.hO(b)
t.u(0,a)
return t},
hQ(a){var t,s
if(A.ik(a))return"{...}"
t=new A.al("")
try{s={}
B.a.j($.ay,a)
t.a+="{"
s.a=!0
a.b9(0,new A.eG(s,t))
t.a+="}"}finally{if(0>=$.ay.length)return A.b($.ay,-1)
$.ay.pop()}s=t.a
return s.charCodeAt(0)==0?s:s},
bj:function bj(a){var _=this
_.a=0
_.f=_.e=_.d=_.c=_.b=null
_.r=0
_.$ti=a},
e3:function e3(a){this.a=a
this.b=null},
bY:function bY(a,b,c){var _=this
_.a=a
_.b=b
_.d=_.c=null
_.$ti=c},
aU:function aU(){},
ck:function ck(){},
eF:function eF(a){this.a=a},
eG:function eG(a,b){this.a=a
this.b=b},
bc:function bc(){},
dc:function dc(){},
dt:function dt(){},
fc:function fc(){},
fY:function fY(a){this.b=0
this.c=a},
jb(a,b){var t=A.lt(a,b)
if(t==null)throw A.a(A.hH("Could not parse BigInt",a))
return t},
lr(a,b){var t,s,r=$.Z(),q=a.length,p=4-q%4
if(p===4)p=0
for(t=0,s=0;s<q;++s){t=t*10+a.charCodeAt(s)-48;++p
if(p===4){r=r.l(0,$.it()).H(0,A.d6(t))
t=0
p=0}}if(b)return r.J(0)
return r},
j4(a){if(48<=a&&a<=57)return a-48
return(a|32)-97+10},
ls(a,b,c){var t,s,r,q,p,o,n,m=a.length,l=m-b,k=B.q.eb(l/4),j=new Uint16Array(k),i=k-1,h=l-i*4
for(t=b,s=0,r=0;r<h;++r,t=q){q=t+1
if(!(t<m))return A.b(a,t)
p=A.j4(a.charCodeAt(t))
if(p>=16)return null
s=s*16+p}o=i-1
if(!(i>=0&&i<k))return A.b(j,i)
j[i]=s
for(;t<m;o=n){for(s=0,r=0;r<4;++r,t=q){q=t+1
if(!(t>=0&&t<m))return A.b(a,t)
p=A.j4(a.charCodeAt(t))
if(p>=16)return null
s=s*16+p}n=o-1
if(!(o>=0&&o<k))return A.b(j,o)
j[o]=s}if(k===1){if(0>=k)return A.b(j,0)
m=j[0]===0}else m=!1
if(m)return $.Z()
m=A.am(k,j)
return new A.a1(m===0?!1:c,j,m)},
lt(a,b){var t,s,r,q,p,o
if(a==="")return null
t=$.kf().aC(a)
if(t==null)return null
s=t.b
r=s.length
if(1>=r)return A.b(s,1)
q=s[1]==="-"
if(4>=r)return A.b(s,4)
p=s[4]
o=s[3]
if(5>=r)return A.b(s,5)
if(p!=null)return A.lr(p,q)
if(o!=null)return A.ls(o,2,q)
return null},
am(a,b){var t,s=b.length
for(;;){if(a>0){t=a-1
if(!(t<s))return A.b(b,t)
t=b[t]===0}else t=!1
if(!t)break;--a}return a},
cs(a,b,c,d){var t,s,r,q=new Uint16Array(d),p=c-b
for(t=a.length,s=0;s<p;++s){r=b+s
if(!(r>=0&&r<t))return A.b(a,r)
r=a[r]
if(!(s<d))return A.b(q,s)
q[s]=r}return q},
n(a){var t
if(a===0)return $.Z()
if(a===1)return $.a9()
if(a===2)return $.hC()
if(Math.abs(a)<4294967296)return A.d6(B.b.aN(a))
t=A.lo(a)
return t},
d6(a){var t,s,r,q,p=a<0
if(p){if(a===-9223372036854776e3){t=new Uint16Array(4)
t[3]=32768
s=A.am(4,t)
return new A.a1(s!==0,t,s)}a=-a}if(a<65536){t=new Uint16Array(1)
t[0]=a
s=A.am(1,t)
return new A.a1(s===0?!1:p,t,s)}if(a<=4294967295){t=new Uint16Array(2)
t[0]=a&65535
t[1]=B.b.aG(a,16)
s=A.am(2,t)
return new A.a1(s===0?!1:p,t,s)}s=B.b.I(B.b.gan(a)-1,16)+1
t=new Uint16Array(s)
for(r=0;a!==0;r=q){q=r+1
if(!(r<s))return A.b(t,r)
t[r]=a&65535
a=B.b.I(a,65536)}s=A.am(s,t)
return new A.a1(s===0?!1:p,t,s)},
lo(a){var t,s,r,q,p,o,n,m
if(isNaN(a)||a==1/0||a==-1/0)throw A.a(A.bo("Value must be finite: "+a))
t=a<0
if(t)a=-a
a=Math.floor(a)
if(a===0)return $.Z()
s=$.ke()
for(r=s.$flags|0,q=0;q<8;++q){r&2&&A.U(s)
if(!(q<8))return A.b(s,q)
s[q]=0}r=J.kv(B.b3.ge9(s))
r.$flags&2&&A.U(r,13)
r.setFloat64(0,a,!0)
p=(s[7]<<4>>>0)+(s[6]>>>4)-1075
o=new Uint16Array(4)
o[0]=(s[1]<<8>>>0)+s[0]
o[1]=(s[3]<<8>>>0)+s[2]
o[2]=(s[5]<<8>>>0)+s[4]
o[3]=s[6]&15|16
n=new A.a1(!1,o,4)
if(p<0)m=n.bZ(0,-p)
else m=p>0?n.aw(0,p):n
if(t)return m.J(0)
return m},
i4(a,b,c,d){var t,s,r,q,p
if(b===0)return 0
if(c===0&&d===a)return b
for(t=b-1,s=a.length,r=d.$flags|0;t>=0;--t){q=t+c
if(!(t<s))return A.b(a,t)
p=a[t]
r&2&&A.U(d)
if(!(q>=0&&q<d.length))return A.b(d,q)
d[q]=p}for(t=c-1;t>=0;--t){r&2&&A.U(d)
if(!(t<d.length))return A.b(d,t)
d[t]=0}return b+c},
j9(a,b,c,d){var t,s,r,q,p,o,n,m=B.b.I(c,16),l=B.b.U(c,16),k=16-l,j=B.b.aw(1,k)-1
for(t=b-1,s=a.length,r=d.$flags|0,q=0;t>=0;--t){if(!(t<s))return A.b(a,t)
p=a[t]
o=t+m+1
n=B.b.bK(p,k)
r&2&&A.U(d)
if(!(o>=0&&o<d.length))return A.b(d,o)
d[o]=(n|q)>>>0
q=B.b.aw(p&j,l)}r&2&&A.U(d)
if(!(m>=0&&m<d.length))return A.b(d,m)
d[m]=q},
i5(a,b,c,d){var t,s,r,q=B.b.I(c,16)
if(B.b.U(c,16)===0)return A.i4(a,b,q,d)
t=b+q+1
A.j9(a,b,c,d)
for(s=d.$flags|0,r=q;--r,r>=0;){s&2&&A.U(d)
if(!(r<d.length))return A.b(d,r)
d[r]=0}s=t-1
if(!(s>=0&&s<d.length))return A.b(d,s)
if(d[s]===0)t=s
return t},
bv(a,b,c,d){var t,s,r,q,p,o,n=B.b.I(c,16),m=B.b.U(c,16),l=16-m,k=B.b.aw(1,m)-1,j=a.length
if(!(n>=0&&n<j))return A.b(a,n)
t=B.b.bK(a[n],m)
s=b-n-1
for(r=d.$flags|0,q=0;q<s;++q){p=q+n+1
if(!(p<j))return A.b(a,p)
o=a[p]
p=B.b.aw((o&k)>>>0,l)
r&2&&A.U(d)
if(!(q<d.length))return A.b(d,q)
d[q]=(p|t)>>>0
t=B.b.bK(o,m)}r&2&&A.U(d)
if(!(s>=0&&s<d.length))return A.b(d,s)
d[s]=t},
as(a,b,c,d){var t,s,r,q,p=b-d
if(p===0)for(t=b-1,s=a.length,r=c.length;t>=0;--t){if(!(t<s))return A.b(a,t)
q=a[t]
if(!(t<r))return A.b(c,t)
p=q-c[t]
if(p!==0)return p}return p},
aY(a,b,c,d,e){var t,s,r,q,p,o
for(t=a.length,s=c.length,r=e.$flags|0,q=0,p=0;p<d;++p){if(!(p<t))return A.b(a,p)
o=a[p]
if(!(p<s))return A.b(c,p)
q+=o+c[p]
r&2&&A.U(e)
if(!(p<e.length))return A.b(e,p)
e[p]=q&65535
q=q>>>16}for(p=d;p<b;++p){if(!(p>=0&&p<t))return A.b(a,p)
q+=a[p]
r&2&&A.U(e)
if(!(p<e.length))return A.b(e,p)
e[p]=q&65535
q=q>>>16}r&2&&A.U(e)
if(!(b>=0&&b<e.length))return A.b(e,b)
e[b]=q},
T(a,b,c,d,e){var t,s,r,q,p,o
for(t=a.length,s=c.length,r=e.$flags|0,q=0,p=0;p<d;++p){if(!(p<t))return A.b(a,p)
o=a[p]
if(!(p<s))return A.b(c,p)
q+=o-c[p]
r&2&&A.U(e)
if(!(p<e.length))return A.b(e,p)
e[p]=q&65535
q=0-(B.b.aG(q,16)&1)}for(p=d;p<b;++p){if(!(p>=0&&p<t))return A.b(a,p)
q+=a[p]
r&2&&A.U(e)
if(!(p<e.length))return A.b(e,p)
e[p]=q&65535
q=0-(B.b.aG(q,16)&1)}},
ja(a,b,c,d,e,f){var t,s,r,q,p,o,n,m,l
if(a===0)return
for(t=b.length,s=d.length,r=d.$flags|0,q=0;--f,f>=0;e=m,c=p){p=c+1
if(!(c<t))return A.b(b,c)
o=b[c]
if(!(e>=0&&e<s))return A.b(d,e)
n=a*o+d[e]+q
m=e+1
r&2&&A.U(d)
d[e]=n&65535
q=B.b.I(n,65536)}for(;q!==0;e=m){if(!(e>=0&&e<s))return A.b(d,e)
l=d[e]+q
m=e+1
r&2&&A.U(d)
d[e]=l&65535
q=B.b.I(l,65536)}},
lq(a,b,c){var t,s,r,q=b.length
if(!(c>=0&&c<q))return A.b(b,c)
t=b[c]
if(t===a)return 65535
s=c-1
if(!(s>=0&&s<q))return A.b(b,s)
r=B.b.al((t<<16|b[s])>>>0,a)
if(r>65535)return 65535
return r},
lp(b3,b4,b5){var t,s,r,q,p,o,n,m,l,k,j,i,h,g,f,e,d,c,b,a,a0,a1,a2,a3,a4,a5,a6="must not be zero",a7=b3.c,a8=b4.c,a9=a7>a8?a7:a8,b0=A.cs(b3.b,0,a7,a9),b1=A.cs(b4.b,0,a8,a9),b2=0
if(a7===0)throw A.a(A.iD(0,"this",a6))
if(a8===0)throw A.a(A.iD(0,"other",a6))
if(a7===1){if(0>=b0.length)return A.b(b0,0)
t=b0[0]===1}else t=!1
if(!t)if(a8===1){if(0>=b1.length)return A.b(b1,0)
t=b1[0]===1}else t=!1
else t=!0
if(t)return $.a9()
if(0>=b0.length)return A.b(b0,0)
t=b1.length
for(;;){if((b0[0]&1)===0){if(0>=t)return A.b(b1,0)
s=(b1[0]&1)===0}else s=!1
if(!s)break
A.bv(b0,a7,1,b0)
A.bv(b1,a8,1,b1);++b2}if(b2>=16){r=B.b.I(b2,16)
a7-=r
a8-=r
q=a9-r}else q=a9
if(0>=t)return A.b(b1,0)
if((b1[0]&1)===1){p=a8
a8=a7
a7=p
p=b1
b1=b0
b0=p}o=A.cs(b0,0,a7,a9)
n=A.cs(b1,0,a8,a9+2)
if(0>=b0.length)return A.b(b0,0)
m=(b0[0]&1)===0
l=q+1
k=l+2
j=$.kh()
if(m){j=new Uint16Array(k)
if(0>=k)return A.b(j,0)
j[0]=1
i=new Uint16Array(k)}else i=j
h=new Uint16Array(k)
g=new Uint16Array(k)
if(0>=k)return A.b(g,0)
g[0]=1
for(t=o.length,s=n.length,f=i.length,e=j.length,d=!1,c=!1,b=!1,a=!1;;){if(0>=t)return A.b(o,0)
while((o[0]&1)===0){A.bv(o,q,1,o)
if(m){if(0>=e)return A.b(j,0)
if((j[0]&1)!==1){if(0>=k)return A.b(h,0)
a0=(h[0]&1)===1}else a0=!0
if(a0){if(d){if(!(q>=0&&q<e))return A.b(j,q)
d=j[q]!==0||A.as(j,q,b1,q)>0
if(d)A.T(j,l,b1,q,j)
else A.T(b1,q,j,q,j)}else A.aY(j,l,b1,q,j)
if(b)A.aY(h,l,b0,q,h)
else{if(!(q>=0&&q<k))return A.b(h,q)
a0=h[q]!==0||A.as(h,q,b0,q)>0
if(a0)A.T(h,l,b0,q,h)
else A.T(b0,q,h,q,h)
b=!a0}}A.bv(j,l,1,j)}else{if(0>=k)return A.b(h,0)
if((h[0]&1)===1)if(b)A.aY(h,l,b0,q,h)
else{if(!(q>=0&&q<k))return A.b(h,q)
a0=h[q]!==0||A.as(h,q,b0,q)>0
if(a0)A.T(h,l,b0,q,h)
else A.T(b0,q,h,q,h)
b=!a0}}A.bv(h,l,1,h)}if(0>=s)return A.b(n,0)
while((n[0]&1)===0){A.bv(n,q,1,n)
if(m){if(0>=f)return A.b(i,0)
if((i[0]&1)===1||(g[0]&1)===1){if(c){if(!(q>=0&&q<f))return A.b(i,q)
c=i[q]!==0||A.as(i,q,b1,q)>0
if(c)A.T(i,l,b1,q,i)
else A.T(b1,q,i,q,i)}else A.aY(i,l,b1,q,i)
if(a)A.aY(g,l,b0,q,g)
else{if(!(q>=0&&q<k))return A.b(g,q)
a0=g[q]!==0||A.as(g,q,b0,q)>0
if(a0)A.T(g,l,b0,q,g)
else A.T(b0,q,g,q,g)
a=!a0}}A.bv(i,l,1,i)}else if((g[0]&1)===1)if(a)A.aY(g,l,b0,q,g)
else{if(!(q>=0&&q<k))return A.b(g,q)
a0=g[q]!==0||A.as(g,q,b0,q)>0
if(a0)A.T(g,l,b0,q,g)
else A.T(b0,q,g,q,g)
a=!a0}A.bv(g,l,1,g)}if(A.as(o,q,n,q)>=0){A.T(o,q,n,q,o)
if(m)if(d===c){a1=A.as(j,l,i,l)
if(a1>0)A.T(j,l,i,l,j)
else{A.T(i,l,j,l,j)
d=!d&&a1!==0}}else A.aY(j,l,i,l,j)
if(b===a){a2=A.as(h,l,g,l)
if(a2>0)A.T(h,l,g,l,h)
else{A.T(g,l,h,l,h)
b=!b&&a2!==0}}else A.aY(h,l,g,l,h)}else{A.T(n,q,o,q,n)
if(m)if(c===d){a3=A.as(i,l,j,l)
if(a3>0)A.T(i,l,j,l,i)
else{A.T(j,l,i,l,i)
c=!c&&a3!==0}}else A.aY(i,l,j,l,i)
if(a===b){a4=A.as(g,l,h,l)
if(a4>0)A.T(g,l,h,l,g)
else{A.T(h,l,g,l,g)
a=!a&&a4!==0}}else A.aY(g,l,h,l,g)}a5=q
for(;;){if(a5>0){a0=a5-1
if(!(a0<t))return A.b(o,a0)
a0=o[a0]===0}else a0=!1
if(!a0)break;--a5}if(a5===0)break}t=A.am(b2>0?A.i5(n,q,b2,n):q,n)
return new A.a1(!1,n,t)},
aF(a,b,c){var t
A.w(a)
A.jp(c)
u.ck.a(b)
t=A.iV(a,c)
if(t!=null)return t
if(b!=null)return b.$1(a)
throw A.a(A.hH(a,null))},
hP(a,b,c,d){var t,s=c?J.iL(a,d):J.kX(a,d)
if(a!==0&&b!=null)for(t=0;t<s.length;++t)s[t]=b
return s},
b7(a,b,c){var t,s,r=A.e([],c.k("y<0>"))
for(t=a.length,s=0;s<a.length;a.length===t||(0,A.i)(a),++s)B.a.j(r,c.a(a[s]))
r.$flags=1
return r},
E(a,b){var t,s
if(Array.isArray(a))return A.e(a.slice(0),b.k("y<0>"))
t=A.e([],b.k("y<0>"))
for(s=J.bB(a);s.m();)B.a.j(t,s.gq())
return t},
iR(a,b){var t=A.b7(a,!1,b)
t.$flags=3
return t},
a4(a,b){return new A.bI(a,A.iO(a,!1,b,!1,!1,""))},
j1(a,b,c){var t=J.bB(b)
if(!t.m())return a
if(c.length===0){do a+=A.l(t.gq())
while(t.m())}else{a+=A.l(t.gq())
while(t.m())a=a+c+A.l(t.gq())}return a},
eu(a){if(typeof a=="number"||A.a5(a)||a==null)return J.b1(a)
if(typeof a=="string")return JSON.stringify(a)
return A.iW(a)},
dn(a){return new A.dm(a)},
bo(a){return new A.aS(!1,null,null,a)},
iD(a,b,c){return new A.aS(!0,a,b,c)},
iX(a,b){return new A.cW(null,null,!0,a,b,"Value not in range")},
av(a,b,c,d,e){return new A.cW(b,c,!0,a,d,"Invalid value")},
hT(a,b,c){if(0>a||a>c)throw A.a(A.av(a,0,c,"start",null))
if(b!=null){if(a>b||b>c)throw A.a(A.av(b,a,c,"end",null))
return b}return c},
hS(a,b){return a},
hI(a,b,c,d){return new A.dx(b,!0,a,d,"Index out of range")},
d4(a){return new A.d3(a)},
j3(a){return new A.dW(a)},
j0(a){return new A.co(a)},
aj(a){return new A.ds(a)},
kQ(a){return new A.fn(a)},
hH(a,b){return new A.ew(a,b)},
kW(a,b,c){var t,s
if(A.ik(a)){if(b==="("&&c===")")return"(...)"
return b+"..."+c}t=A.e([],u.s)
B.a.j($.ay,a)
try{A.ml(a,t)}finally{if(0>=$.ay.length)return A.b($.ay,-1)
$.ay.pop()}s=A.j1(b,u.hf.a(t),", ")+c
return s.charCodeAt(0)==0?s:s},
hK(a,b,c){var t,s
if(A.ik(a))return b+"..."+c
t=new A.al(b)
B.a.j($.ay,a)
try{s=t
s.a=A.j1(s.a,a,", ")}finally{if(0>=$.ay.length)return A.b($.ay,-1)
$.ay.pop()}t.a+=c
s=t.a
return s.charCodeAt(0)==0?s:s},
ml(a,b){var t,s,r,q,p,o,n,m=a.gv(a),l=0,k=0
for(;;){if(!(l<80||k<3))break
if(!m.m())return
t=A.l(m.gq())
B.a.j(b,t)
l+=t.length+2;++k}if(!m.m()){if(k<=5)return
if(0>=b.length)return A.b(b,-1)
s=b.pop()
if(0>=b.length)return A.b(b,-1)
r=b.pop()}else{q=m.gq();++k
if(!m.m()){if(k<=4){B.a.j(b,A.l(q))
return}s=A.l(q)
if(0>=b.length)return A.b(b,-1)
r=b.pop()
l+=s.length+2}else{p=m.gq();++k
for(;m.m();q=p,p=o){o=m.gq();++k
if(k>100){for(;;){if(!(l>75&&k>3))break
if(0>=b.length)return A.b(b,-1)
l-=b.pop().length+2;--k}B.a.j(b,"...")
return}}r=A.l(q)
s=A.l(p)
l+=s.length+r.length+4}}if(k>b.length+2){l+=5
n="..."}else n=null
for(;;){if(!(l>80&&b.length>3))break
if(0>=b.length)return A.b(b,-1)
l-=b.pop().length+2
if(n==null){l+=5
n="..."}}if(n!=null)B.a.j(b,n)
B.a.j(b,r)
B.a.j(b,s)},
eI(a,b,c,d){var t
if(B.o===c){t=J.az(a)
b=J.az(b)
return A.hY(A.bt(A.bt($.hD(),t),b))}if(B.o===d){t=J.az(a)
b=J.az(b)
c=J.az(c)
return A.hY(A.bt(A.bt(A.bt($.hD(),t),b),c))}t=J.az(a)
b=J.az(b)
c=J.az(c)
d=J.az(d)
d=A.hY(A.bt(A.bt(A.bt(A.bt($.hD(),t),b),c),d))
return d},
a1:function a1(a,b,c){this.a=a
this.b=b
this.c=c},
fe:function fe(){},
ff:function ff(){},
S:function S(){},
dm:function dm(a){this.a=a},
d2:function d2(){},
aS:function aS(a,b,c,d){var _=this
_.a=a
_.b=b
_.c=c
_.d=d},
cW:function cW(a,b,c,d,e,f){var _=this
_.e=a
_.f=b
_.a=c
_.b=d
_.c=e
_.d=f},
dx:function dx(a,b,c,d,e){var _=this
_.f=a
_.a=b
_.b=c
_.c=d
_.d=e},
d3:function d3(a){this.a=a},
dW:function dW(a){this.a=a},
co:function co(a){this.a=a},
ds:function ds(a){this.a=a},
dI:function dI(){},
d_:function d_(){},
fn:function fn(a){this.a=a},
ew:function ew(a,b){this.a=a
this.b=b},
dy:function dy(){},
p:function p(){},
M:function M(a,b,c){this.a=a
this.b=b
this.$ti=c},
b9:function b9(){},
t:function t(){},
al:function al(a){this.a=a},
mR(a){var t,s,r,q,p
try{t=A.u(new A.ct(a,"\u8bf7\u6c42",100).bi(),"","\u8bf7\u6c42")
q=A.N(A.j(["ok",!0,"result",A.mS(t)],u.N,u.X))
return q}catch(p){q=A.aI(p)
if(q instanceof A.I){s=q
return A.N(A.j(["ok",!1,"error",s.aj()],u.N,u.K))}else{r=q
q=A.N(A.j(["ok",!1,"error",A.d("E_INTERNAL","\u5f15\u64ce\u5185\u90e8\u9519\u8bef\uff1a"+A.l(r),"",null).aj()],u.N,u.K))
return q}}},
mS(a2){var t,s,r,q,p,o,n,m,l,k,j,i,h,g,f,e,d,c,b="input",a="options",a0="/options",a1="params"
A.D(a2,B.dl,"","\u8bf7\u6c42")
t=A.A(a2,"op","","\u8bf7\u6c42")
if(!B.ag.t(0,t))throw A.a(A.d("E_REQUEST","\u4e0d\u652f\u6301\u7684\u64cd\u4f5c\u300c"+t+"\u300d\uff1b\u53ef\u9009\uff1a"+B.ag.A(0,"\u3001"),"/op",null))
if(t==="engineInfo")return A.j(["engine","salary_rules","version","1.0.0","language",1],u.N,u.K)
if(t==="legacyConvert")return A.mC(a2.h(0,b))
if(a2.h(0,a)!=null){s=A.u(a2.h(0,a),a0,a)
A.D(s,B.dK,a0,a)
r=A.an(s,"stepBudget",a0,a,2e5,1)
q=new A.du(262144,5000,32,50,100,30,200,r==null?2e5:r,1e4)}else q=B.ar
p=a2.h(0,"package")
if(t==="gate")return A.n2(p,a2.h(0,b),q)
o=typeof p=="string"?A.hW(p,q):A.dP(p,q)
switch(t){case"check":return A.mG(o)
case"runTests":n=A.jT(o,null,q)
m=B.a.eg(n,new A.hl())
l=A.e([],u.d)
for(k=n.length,j=u.N,i=u.X,h=0;h<n.length;n.length===k||(0,A.i)(n),++h){g=n[h]
l.push(A.j(["name",g.a,"passed",g.b,"message",g.c],j,i))}return A.j(["passed",m,"results",l],j,u.K)
case"canonical":m=o.d
return A.j(["id",o.f,"version",o.w,"language",1,"source",o.x,"canonical",A.N(m),"contentHash",o.e,"computationDigest",A.aP(A.aR(B.d.a_(A.N(A.dj(m)))))],u.N,u.X)
case"translate":f=new A.e7(o,A.e([],u.s)).aM()
return A.j(["lines",f,"text",B.a.A(f,"\n")],u.N,u.K)
case"identity":return A.m5(o,a2.h(0,b))
case"versionCheck":e=A.u(a2.h(0,b),"/input","\u7248\u672c\u68c0\u67e5\u8bf7\u6c42")
A.D(e,B.cY,"/input","\u7248\u672c\u68c0\u67e5\u8bf7\u6c42")
d=e.h(0,"previous")
return A.jG(typeof d=="string"?A.hW(d,q):A.dP(d,q),o)
case"semanticSuite":return A.jU(o,q,a2.h(0,a1))
case"explain":m=a2.h(0,a1)
return A.mK(o,a2.h(0,b),q,m)}c=A.dR(o,null,q,a2.h(0,a1))
e=a2.h(0,b)
switch(t){case"session":return c.aE(e)
case"sessions":return c.av(e)
case"period":return c.aR(e)
case"periodFor":return c.bj(e)
case"trial":return A.jV(c,e)
default:return c.aL(e)}},
m5(a,b){var t,s,r,q,p,o,n,m,l="/input",k="\u5bfc\u5165\u8eab\u4efd\u8bf7\u6c42",j="existing",i="\u5df2\u6709\u89c4\u5219\u5305",h=A.u(b,l,k)
A.D(h,B.dt,l,k)
t=h.h(0,j)==null?B.n:A.X(h.h(0,j),A.f(l,j),j)
s=A.A(h,"channel",l,k)
r=A.e([],u.cH)
for(q=0;q<t.length;++q){p=t[q]
o=A.h(j,"~","~0")
n=A.h(o,"/","~1")
o=A.h(""+q,"~","~0")
o="/input/"+n+"/"+A.h(o,"/","~1")
m=A.u(p,o,i)
A.D(m,B.dM,o,i)
r.push(new A.b3(A.A(m,"id",o,i),A.A(m,"version",o,i),A.A(m,"contentHash",o,i)))}return A.n1(a,s,r,A.F(h,"random",l,k))},
mG(a){var t,s,r,q,p,o,n,m,l,k,j=u.N,i=u.X,h=A.o(j,i)
h.i(0,"id",a.f)
h.i(0,"name",a.r)
h.i(0,"version",a.w)
h.i(0,"language",1)
h.i(0,"source",a.x)
h.i(0,"scope",a.y)
h.i(0,"digest",a.e)
h.i(0,"nodeCount",a.cx)
t=a.z
s=A.v(t).k("O<1>")
t=A.E(new A.O(t,s),s.k("p.E"))
h.i(0,"parameters",t)
t=u.s
s=A.e([],t)
for(r=a.Q,r=new A.P(r,r.r,r.e,A.v(r).k("P<2>"));r.m();)s.push(r.d.a)
h.i(0,"customFields",s)
s=A.o(j,u.h)
for(r=a.as.gaq(),r=r.gv(r);r.m();){q=r.gq()
p=q.a
o=A.e([],t)
for(q=q.b,n=q.length,m=0;m<q.length;q.length===n||(0,A.i)(q),++m)o.push(q[m].b)
s.i(0,p,o)}h.i(0,"session",s)
t=A.e([],t)
for(s=a.at,r=s.length,m=0;m<s.length;s.length===r||(0,A.i)(s),++m)t.push(s[m].a)
h.i(0,"obligations",t)
t=s.length
if(t!==0){r=A.o(j,j)
for(m=0;m<s.length;s.length===t||(0,A.i)(s),++m){l=s[m]
r.i(0,l.a,l.CW)}h.i(0,"obligationSettlement",r)}t=a.ay
if(t!=null){i=A.o(j,i)
i.i(0,"type",t.a)
i.i(0,"timezone",t.b)
s=t.c
if(s!=null)i.i(0,"closeDelayDays",s)
s=t.d
if(s!=null){--s
if(!(s>=0&&s<7))return A.b(B.r,s)
i.i(0,"weekStart",B.r[s])}s=t.e
if(s!=null)i.i(0,"startDay",s)
t=t.f
if(t!=null)i.i(0,"days",t)
h.i(0,"periodDefinition",i)}i=a.ax
if(i!=null){t=A.e([],u.fy)
for(s=i.b,r=s.length,q=u.u,m=0;m<s.length;s.length===r||(0,A.i)(s),++m){k=s[m]
p=k.a
if(p==null)p="add"
t.push(A.j(["lineId",k.b,"settlement",k.z,"mode",p],j,q))}h.i(0,"period",A.j(["lines",t,"replaces",i.c.length],j,u.K))}h.i(0,"tests",a.ch.length)
h.i(0,"engine","1.0.0")
return h},
hl:function hl(){},
dR(a,b,c,d){return new A.f0(a,A.iY(a.z,d,c),c,new A.ev(a.Q),b)},
ip(a,b){var t,s,r,q,p,o,n="pricingKey",m="\u8ba1\u4ef7\u952e",l="utc",k=a.h(0,n)
if(k!=null){t=A.u(k,A.f(b,n),m)
A.D(t,B.dd,A.f(b,n),m)
s=A.f(b,n)
r=A.i0(A.A(t,l,s,m),A.f(s,l))
q=A.an(t,"clock",s,m,null,0)
if(q==null)q=0
return new A.bO(r,q,A.A(t,"id",s,m))}p=a.h(0,l)
o=a.h(0,"id")
if(typeof p!="string"||typeof o!="string")throw A.a(A.d("E_INPUT","\u7f3a\u5c11\u8ba1\u4ef7\u952e\uff1a\u9700\u8981 pricingKey\uff0c\u6216\u540c\u65f6\u63d0\u4f9b utc \u4e0e id",b,null))
return new A.bO(A.i0(p,A.f(b,l)),0,o)},
f0:function f0(a,b,c,d,e){var _=this
_.a=a
_.b=b
_.c=c
_.d=d
_.e=e
_.f=$},
f5:function f5(a,b){this.a=a
this.b=b},
f3:function f3(a,b,c,d){var _=this
_.a=a
_.b=b
_.c=c
_.d=d},
f4:function f4(a,b,c){this.a=a
this.b=b
this.c=c},
f7:function f7(){},
f1:function f1(a,b){this.a=a
this.b=b},
f6:function f6(){},
f2:function f2(){},
be:function be(a,b,c,d,e,f,g){var _=this
_.a=a
_.b=b
_.c=c
_.d=d
_.e=e
_.f=f
_.r=g},
dZ:function dZ(a,b,c){this.a=a
this.b=b
this.c=c},
bU:function bU(a,b,c,d){var _=this
_.a=a
_.b=b
_.c=c
_.d=d},
bb:function bb(a,b,c){this.a=a
this.b=b
this.c=c},
dO:function dO(a,b){this.a=a
this.b=b},
b2:function b2(a,b){this.a=a
this.b=b},
e0:function e0(a,b){this.a=a
this.b=b},
bg:function bg(a,b,c){this.a=a
this.b=b
this.c=c},
ej:function ej(a,b,c,d,e,f,g){var _=this
_.a=a
_.b=b
_.c=c
_.d=d
_.e=0
_.f=e
_.r=f
_.w=g},
eo:function eo(a,b){this.a=a
this.b=b},
eq:function eq(a,b,c,d){var _=this
_.a=a
_.b=b
_.c=c
_.d=d},
ep:function ep(a,b,c,d){var _=this
_.a=a
_.b=b
_.c=c
_.d=d},
el:function el(a,b,c){this.a=a
this.b=b
this.c=c},
em:function em(){},
en:function en(){},
ek:function ek(a){this.a=a},
mE(a1,a2){var t,s,r,q,p,o,n,m,l,k,j,i,h,g,f=A.e([],u.gr),e=new A.ha(a2,f),d=new A.hb(A.a_(u.N),a2,f,e,a1),c=new A.hc(d,e),b=a1.b,a=A.v(b).k("O<1>"),a0=A.E(new A.O(b,a),a.k("p.E"))
B.a.W(a0)
for(a=a0.length,t=0;t<a0.length;a0.length===a||(0,A.i)(a0),++t){s=b.h(0,a0[t])
s.toString
d.$1(s)}for(b=B.i.gM(),b=b.gv(b),a=a2.e,s=u.s,r=a1.as;b.m();){q=b.gq()
p=r.h(0,q)
if(p==null)continue
o=A.h(q,"~","~0")
n=A.h(o,"/","~1")
o=B.i.h(0,q)
m=A.e([],s)
if(!a.t(0,q))m.push("\u81f3\u5c11\u4e00\u6761\u8d70\u5230\u8be5\u5206\u652f\u7684\u6d4b\u8bd5")
B.a.j(f,new A.ac("stage","/session/"+n,"\u5355\u8282\u8bfe"+A.l(o),m))
for(q=p.b,o=q.length,t=0;t<q.length;q.length===o||(0,A.i)(q),++t)c.$1(q[t])}for(b=a1.at,a=b.length,r=a2.y,t=0;t<b.length;b.length===a||(0,A.i)(b),++t){l=b[t]
for(q=l.c,o=[q,l.d,l.w,l.ax],k=0;k<4;++k){j=o[k]
if(j!=null)d.$1(j.a)}if(q!=null)e.$5("when",q.a.a,"\u6743\u76ca\u300c"+l.a+"\u300d\u7684\u521b\u5efa\u6761\u4ef6\uff08when\uff09","\u6761\u4ef6\u6210\u7acb\uff08\u521b\u5efa\u6743\u76ca\uff09","\u6761\u4ef6\u4e0d\u6210\u7acb\uff08\u4e0d\u521b\u5efa\uff09")
q=l.a
i=r.h(0,q)
if(i==null)i=B.j
o=A.e([],s)
if(!i.t(0,"created"))o.push("\u521b\u5efa\u6743\u76ca")
if(!i.t(0,"redeemed"))o.push("\u5151\u73b0\u6743\u76ca")
m=l.y
if(m>1&&!i.t(0,"partial"))o.push("\u90e8\u5206\u5151\u73b0\uff08\u5206 "+m+" \u671f\u4e2d\u7684\u4e2d\u9014\u4e00\u671f\uff09")
m=l.at
if(m!=null&&!i.t(0,"expired"))o.push("\u5230\u671f\u4f5c\u5e9f\uff08"+A.l(m)+" \u5929\u540e\u4ecd\u6709\u5269\u4f59\uff09")
B.a.j(f,new A.ac("obligation",l.ch,"\u5ef6\u8fdf\u6743\u76ca\u300c"+q+"\u300d",o))}h=a1.ax
if(h!=null){g=a1.d.C("monthly")?"/monthly":"/period"
b=A.e([],s)
if(a2.f===0)b.push("\u81f3\u5c11\u4e00\u6761\u671f\u95f4\uff08period \u6216 month\uff09\u6d4b\u8bd5")
if(!a2.r)b.push("\u8bfe\u6b21\u6070\u597d\u843d\u5728\u671f\u95f4\u7b2c\u4e00\u5929\u6216\u6700\u540e\u4e00\u5929\uff08\u5e94\u8ba1\u5165\uff09")
if(!a2.w)b.push("\u8bfe\u6b21\u843d\u5728\u671f\u95f4\u4e4b\u5916\uff08\u5e94\u88ab\u6392\u9664\uff09")
B.a.j(f,new A.ac("period",g,"\u671f\u95f4\u9636\u6bb5",b))
for(b=h.c,a=b.length,t=0;t<b.length;b.length===a||(0,A.i)(b),++t){r=b[t].a.a
d.$1(r)
e.$5("when",r.a,"\u66ff\u4ee3\u6309\u8bfe\u8ba1\u85aa\u7684\u6761\u4ef6\uff08when\uff09","\u6761\u4ef6\u6210\u7acb\uff08\u8be5\u8bfe\u88ab\u671f\u95f4\u91d1\u989d\u66ff\u4ee3\uff09","\u6761\u4ef6\u4e0d\u6210\u7acb\uff08\u8be5\u8bfe\u4ecd\u6309\u8bfe\u8ba1\u85aa\uff09")}for(b=h.b,a=b.length,t=0;t<b.length;b.length===a||(0,A.i)(b),++t)c.$1(b[t])}if(A.mn(a1)){b=A.e([],s)
if(!a2.x)b.push("\u4e00\u6761 sessions \u6279\u91cf\u6d4b\u8bd5\uff0c\u5176\u4e2d\u540c\u4e00\u5b66\u751f\u6709\u4e24\u8282\u8bfe\u7684 UTC \u5f00\u59cb\u65f6\u95f4\u5b8c\u5168\u76f8\u540c")
B.a.j(f,new A.ac("sameInstant","/tests","\u89c4\u5219\u8bfb\u53d6\u5b66\u751f\u7d2f\u8ba1\u8bfe\u65f6\uff08student.priorRegularHours\u2026\uff09\uff0c\u540c\u4e00\u65f6\u523b\u7684\u591a\u8282\u8bfe\u4e5f\u8981\u4f9d\u6b21\u7d2f\u8ba1\uff08D30\uff09",b))}return f},
mw(a3,a4,a5){var t,s,r,q,p,o,n,m,l,k,j,i,h,g,f,e,d,c,b,a,a0,a1,a2
A:{if(a3 instanceof A.bS){t=new A.aa("\u7d2f\u8fdb\u6863\u4f4d\uff08tiered\uff09",a3.f)
break A}if(a3 instanceof A.bu){t=new A.aa("\u5206\u6863\u53d6\u503c\uff08tier_pick\uff09",a3.f)
break A}if(a3 instanceof A.bR){t=new A.aa("\u5206\u6bb5\u8ba1\u4ef7\uff08segmented\uff0c\u6309\u533a\u95f4\u8d77\u70b9\uff09",a3.w)
break A}if(a3 instanceof A.bn){t=new A.aa("\u8bfe\u65f6\u5206\u914d\uff08allocate\uff0c\u6309\u5404\u7ec4\u603b\u6570\u91cf\uff09",a3.r)
break A}t=new A.aa("\u6863\u4f4d",a3)
break A}s=t.a
r=t.b
q=a3 instanceof A.bu||a3 instanceof A.bn
t=a3.a
p=a5.c.h(0,t)
if(p==null)return new A.ac("tier",t,s,A.e(["\u81f3\u5c11\u4e00\u6761\u6267\u884c\u5230\u8be5\u6863\u4f4d\u8ba1\u7b97\u7684\u6d4b\u8bd5"],u.s))
o=r instanceof A.aX?r.e:null
if(r instanceof A.aB){n=a4.z.h(0,r.e)
m=n==null?null:n.w
if(m instanceof A.ae)o=m}l=A.e([],u.ev)
if(o!=null)for(n=o.a,k=n.length,j=0;j<n.length;n.length===k||(0,A.i)(n),++j){i=n[j]
B.a.j(l,new A.c0(i.a===0,i.b))
h=i.c
if(h!=null)B.a.j(l,new A.c0(!1,h))}else{n=a5.d.h(0,t)
n.toString
k=A.v(n).k("ad<2>")
g=A.E(new A.ad(n,k),k.k("p.E"))
B.a.W(g)
for(f=0;f<g.length;++f)B.a.j(l,new A.c0(f===0,g[f]))}e=A.e([],u.s)
d=A.a_(u.N)
for(n=l.length,j=0;j<l.length;l.length===n||(0,A.i)(l),++j){c=l[j]
k=c.b
b=k.B()
if(!d.j(0,b))continue
a=p.h(0,b)
if(a==null)a=B.j
h=$.G()
if(k.a.l(0,h.b).n(0,h.a.l(0,k.b))>0)a0=q&&c.a
else a0=!0
for(a1=0;a1<3;++a1){a2=B.ay[a1]
if(a2==="below"&&a0)continue
if(!a.t(0,a2))B.a.j(e,"\u6570\u503c"+A.l(B.aP.h(0,a2))+"\u8fb9\u754c "+b)}}return new A.ac("tier",t,s,e)},
mn(a){var t,s,r,q,p=new A.h3()
for(t=a.as.gaq(),t=t.gv(t);t.m();)for(s=t.gq().b,r=s.length,q=0;q<s.length;s.length===r||(0,A.i)(s),++q)if(B.a.aa(s[q].gaQ(),new A.h2(p)))return!0
return!1},
ac:function ac(a,b,c,d){var _=this
_.a=a
_.b=b
_.c=c
_.d=d},
ha:function ha(a,b){this.a=a
this.b=b},
hb:function hb(a,b,c,d,e){var _=this
_.a=a
_.b=b
_.c=c
_.d=d
_.e=e},
hc:function hc(a,b){this.a=a
this.b=b},
h3:function h3(){},
h2:function h2(a){this.a=a},
es:function es(a,b,c,d,e,f){var _=this
_.a=a
_.b=b
_.c=c
_.d=d
_.e=e
_.f=0
_.x=_.w=_.r=!1
_.y=f},
et:function et(a,b){this.a=a
this.b=b},
ap(a){var t,s,r,q,p,o=null,n=$.k0().aC(a)
if(n==null)return o
t=n.b
if(1>=t.length)return A.b(t,1)
s=t[1]
s.toString
r=A.aF(s,o,o)
if(2>=t.length)return A.b(t,2)
s=t[2]
s.toString
q=A.aF(s,o,o)
if(3>=t.length)return A.b(t,3)
t=t[3]
t.toString
p=A.aF(t,o,o)
if(r<1900||r>9999||q<1||q>12)return o
if(p<1||p>A.eE(r,q))return o
return new A.a8(r,q,p)},
cL(a,b,c){var t=A.ap(a)
if(t==null)throw A.a(A.d("E_DATE",c+"\u300c"+a+"\u300d\u4e0d\u662f\u6709\u6548\u7684 YYYY-MM-DD \u65e5\u671f",b,null))
return t},
eE(a,b){var t
if(b===2)t=B.b.U(a,4)===0&&B.b.U(a,100)!==0||B.b.U(a,400)===0
else t=!1
if(t)t=29
else{t=b-1
if(!(t>=0&&t<12))return A.b(B.N,t)
t=B.N[t]}return t},
ag(a){var t=a+719468,s=B.b.I(t>=0?t:t-146096,146097),r=t-s*146097,q=B.b.I(r-B.b.I(r,1460)+B.b.I(r,36524)-B.b.I(r,146096),365),p=r-(365*q+B.b.I(q,4)-B.b.I(q,100)),o=B.b.I(5*p+2,153),n=B.b.I(153*o+2,5),m=o<10?o+3:o-9,l=m<=2?1:0
return new A.a8(q+s*400+l,m,p-n+1)},
i0(a,b){var t,s,r,q,p,o,n,m=null,l=$.kd().aC(a),k=l==null
if(k)t=m
else{s=l.b
if(1>=s.length)return A.b(s,1)
s=s[1]
s.toString
t=A.ap(s)}if(k||t==null)throw A.a(A.d("E_DATE","UTC \u65f6\u95f4\u300c"+a+"\u300d\u683c\u5f0f\u4e0d\u6b63\u786e\uff0c\u5e94\u4e3a 2026-11-01T02:00:00Z \u5f62\u5f0f",b,m))
k=l.b
if(2>=k.length)return A.b(k,2)
s=k[2]
s.toString
r=A.aF(s,m,m)
if(3>=k.length)return A.b(k,3)
s=k[3]
s.toString
q=A.aF(s,m,m)
if(4>=k.length)return A.b(k,4)
s=k[4]
s.toString
p=A.aF(s,m,m)
if(r>23||q>59||p>59)throw A.a(A.d("E_DATE","UTC \u65f6\u95f4\u300c"+a+"\u300d\u7684\u65f6\u5206\u79d2\u65e0\u6548",b,m))
if(5>=k.length)return A.b(k,5)
o=k[5]
if(o==null)o=""
n=o.length===0?0:A.aF(B.c.em(o,9,"0"),m,m)
return new A.cq(t.gE()*86400+r*3600+q*60+p,n,a)},
a8:function a8(a,b,c){this.a=a
this.b=b
this.c=c},
cq:function cq(a,b,c){this.a=a
this.b=b
this.c=c},
bO:function bO(a,b,c){this.a=a
this.b=b
this.c=c},
d(a,b,c,d){var t=d==null?B.h:d
return new A.I(a,b,c,A.iR(t,u.N))},
f(a,b){var t=A.l(b)
t=A.h(t,"~","~0")
return a+"/"+A.h(t,"/","~1")},
I:function I(a,b,c,d){var _=this
_.a=a
_.b=b
_.c=c
_.d=d},
kR(a2,a3,a4){var t,s,r,q,p,o,n,m,l,k,j,i,h,g,f=null,e="/explain",d="E_SCHEMA",c="~0",b="~1",a="\u89c4\u5219\u8bf4\u660e",a0="empty",a1="when"
if(a2==null)return B.aD
t=A.X(a2,e,"explain")
if(t.length>100)throw A.a(A.d(d,"explain \u6700\u591a 100 \u6761",e,f))
s=A.e([],u.D)
for(r=u.N,q=0;q<t.length;++q){p=t[q]
o=""+q
n=A.h(o,"~",c)
p=A.u(p,"/explain/"+A.h(n,"/",b),a)
o=A.h(o,"~",c)
o="/explain/"+A.h(o,"/",b)
A.D(p,B.dF,o,a)
m=A.A(p,"text",o,a)
l=A.F(p,"forEach",o,a)
k=A.F(p,a0,o,a)
if(l!=null){j=a4.h(0,l)
if(j!=null){n=j.c
n=n!=="tiers"&&n!=="grade_columns"}else n=!0
if(n)A.K(A.d(d,"forEach \u5fc5\u987b\u662f\u6863\u4f4d\uff08tiers\uff09\u6216\u5e74\u7ea7\u8868\uff08grade_columns\uff09\u53c2\u6570\u7684\u952e\uff1a\u300c"+l+"\u300d",A.f(o,"forEach"),f))
if(j.c==="grade_columns"){n=A.bs(["key","label"],r)
n.u(0,j.e.gM())
i=n}else{n=A.bs(["from","to"],r)
h=j.f
h=h==null?f:new A.O(h,A.v(h).k("O<1>"))
if(h!=null)n.u(0,h)
i=n}}else{if(k!=null)A.K(A.d(d,"empty \u53ea\u80fd\u548c forEach \u4e00\u8d77\u4f7f\u7528",A.f(o,a0),f))
i=B.j}n=A.h("text","~",c)
o+="/"
A.iJ(m,o+A.h(n,"/",b),a4,i)
if(k!=null){n=A.h(a0,"~",c)
A.iJ(k,o+A.h(n,"/",b),a4,B.j)}if(p.h(0,a1)!=null){p=p.h(0,a1)
n=A.h(a1,"~",c)
g=a3.ao(p,o+A.h(n,"/",b))
B.e2.ak(g.b)}else g=f
s.push(new A.dw(m,g,l,k))}return s},
iJ(a,b,c,d){var t,s,r,q,p,o,n="E_SCHEMA",m=null
if(a.length>500)throw A.a(A.d(n,"\u89c4\u5219\u8bf4\u660e\u6bcf\u6761\u6700\u591a 500 \u4e2a\u5b57\u7b26",b,m))
t=$.iv()
if(B.c.t(A.h(a,t,""),A.a4("[{}]",!0)))throw A.a(A.d(n,"\u89c4\u5219\u8bf4\u660e\u4e2d\u7684\u82b1\u62ec\u53f7\u53ea\u80fd\u7528\u6765\u5199\u5360\u4f4d\u7b26\uff0c\u4f8b\u5982 {monthlyQuota}",b,m))
for(t=t.b4(0,a),t=new A.cr(t.a,t.b,t.c),s=u.e;t.m();){r=t.d
q=(r==null?s.a(r):r).b
if(1>=q.length)return A.b(q,1)
q=q[1]
q.toString
if(d.t(0,q))continue
p=c.h(0,q)
if(p==null){t=d.ga0(d)?"":"\uff0c\u4e5f\u4e0d\u662f\u672c\u884c\u53ef\u7528\u7684 "+d.A(0,"\u3001")
throw A.a(A.d("E_UNKNOWN_PARAM","\u89c4\u5219\u8bf4\u660e\u4e2d\u7684\u5360\u4f4d\u7b26 {"+q+"} \u4e0d\u662f\u53c2\u6570\u952e"+t,b,m))}o=p.c
if(o==="tiers"||o==="grade_columns")throw A.a(A.d(n,"\u6863\u4f4d\u6216\u5e74\u7ea7\u8868\u53c2\u6570 {"+q+"} \u4e0d\u80fd\u76f4\u63a5\u5199\u8fdb\u6587\u5b57\uff0c\u8bf7\u7528 forEach \u9010\u884c\u5217\u51fa",b,m))}},
mK(c5,c6,c7,c8){var t,s,r,q,p,o,n,m,l,k,j,i,h,g,f,e,d,c,b,a,a0,a1,a2,a3,a4,a5,a6,a7,a8,a9,b0,b1,b2,b3,b4,b5,b6="grades",b7="~0",b8="~1",b9="\u5e74\u7ea7",c0=A.dR(c5,null,c7,c8),c1=u.s,c2=A.e([],c1),c3=u.N,c4=A.o(c3,c3)
if(c6!=null){t=A.u(c6,"/input","\u89c4\u5219\u8bf4\u660e\u8bf7\u6c42")
A.D(t,B.dr,"/input","\u89c4\u5219\u8bf4\u660e\u8bf7\u6c42")
if(t.h(0,b6)!=null){s=A.X(t.h(0,b6),"/input/grades",b6)
for(r=0;r<s.length;++r){q=s[r]
p=""+r
o=A.h(p,"~",b7)
n=A.u(q,"/input/grades/"+A.h(o,"/",b8),b9)
q=A.h(p,"~",b7)
A.D(n,B.a1,"/input/grades/"+A.h(q,"/",b8),b9)
q=A.h(p,"~",b7)
m=A.A(n,"key","/input/grades/"+A.h(q,"/",b8),b9)
if(c4.C(m))continue
B.a.j(c2,m)
q=A.h(p,"~",b7)
q=A.F(n,"label","/input/grades/"+A.h(q,"/",b8),b9)
c4.i(0,m,q==null?m:q)}}}l=c0.b.a
k=new A.hg(c2,c4)
j=new A.he(new A.hi(l))
i=A.e([],c1)
for(q=c5.a,p=q.length,o=c5.z,h=u.gE,g=u.f,f=c0.c.w,e=c0.e,d=u.d,c=u.bK,b=u.X,a=0;a0=q.length,a<a0;q.length===p||(0,A.i)(q),++a){a1=q[a]
a2=a1.c
if(a2!=null&&!a2.a.a7(new A.dv(g.a(B.e),l,f,e,A.e([],d),A.e([],c1),A.o(c3,c),A.o(c3,b),A.a_(c3)),"\u89c4\u5219\u8bf4\u660e\u7684\u6761\u4ef6"))continue
a3=a1.d
if(a3==null){B.a.j(i,j.$2(a1.b,B.C))
continue}a0=o.h(0,a3)
a0.toString
a4=l.h(0,a3)
a5=A.e([],h)
if(a4 instanceof A.aA)for(a6=k.$1(a4),a7=a6.length,a0=a0.e,a8=0;a8<a6.length;a6.length===a7||(0,A.i)(a6),++a8){a9=a6[a8]
b0=A.o(c3,c3)
b1=a9.a
b0.i(0,"key",b1)
b2=c4.h(0,b1)
b0.i(0,"label",b2==null?b1:b2)
for(b1=a0.gaq(),b1=b1.gv(b1),b2=a9.b;b1.m();){b3=b1.gq().a
b0.i(0,b3,A.di(b2.h(0,b3)))}B.a.j(a5,b0)}else if(a4 instanceof A.ae)for(a6=a4.a,a7=a6.length,a0=a0.f,a8=0;a8<a6.length;a6.length===a7||(0,A.i)(a6),++a8){b4=a6[a8]
b0=A.o(c3,c3)
b0.i(0,"from",b4.b.B())
b1=b4.c
b0.i(0,"to",b1==null?"\u4e0d\u5c01\u9876":b1.B())
b1=a0==null?null:new A.O(a0,A.v(a0).k("O<1>"))
b1=J.bB(b1==null?B.p:b1)
b2=b4.d
while(b1.m()){b3=b1.gq()
b0.i(0,b3,A.di(b2.h(0,b3)))}B.a.j(a5,b0)}a0=a5.length
if(a0===0){a0=a1.e
if(a0!=null)B.a.j(i,j.$2(a0,B.C))
continue}for(a6=a1.b,a8=0;a8<a5.length;a5.length===a0||(0,A.i)(a5),++a8)B.a.j(i,j.$2(a6,a5[a8]))}b5=a0===0
if(b5)B.a.u(i,A.m4(c5,l,k))
c1=A.j(["id",c5.f,"version",c5.w,"name",c5.r],c3,c3)
q=b5?"generated":"package"
p=B.a.A(i,"\n")
d=A.e([],d)
for(o=new A.P(o,o.r,o.e,A.v(o).k("P<2>"));o.m();){h=o.d
g=h.a
d.push(A.j(["key",g,"label",h.b,"type",h.c,"value",A.eb(l.h(0,g))],c3,b))}return A.j(["package",c1,"source",q,"lines",i,"text",p,"parameters",d],c3,b)},
m4(a,b,c){var t,s,r,q,p,o,n,m,l,k,j,i,h,g=u.s,f=A.e(["\u89c4\u5219\u5305\u300c"+a.r+"\u300d\uff08"+a.w+"\uff09\u5f53\u524d\u53c2\u6570\uff1a"],g)
for(t=a.z,t=new A.P(t,t.r,t.e,A.v(t).k("P<2>"));t.m();){s=t.d
r=b.h(0,s.a)
if(r instanceof A.aA){q=c.$1(r)
p=s.b
o=J.ed(q)?"\u6ca1\u6709\u586b\u5199\u4efb\u4f55\u5e74\u7ea7":""
B.a.j(f,p+"\uff1a"+o)
for(p=q.length,s=s.e,n=0;n<q.length;q.length===p||(0,A.i)(q),++n){m=q[n]
o=A.e([],g)
for(l=s.gaq(),l=l.gv(l),k=m.b;l.m();){j=l.gq()
o.push(j.b+" "+A.di(k.h(0,j.a)))}B.a.j(f,"  "+m.a+"\uff1a"+B.a.A(o,"\uff0c"))}}else{s=s.b+"\uff1a"
if(r instanceof A.ae){p=r.a
B.a.j(f,s+(p.length===0?"\u6ca1\u6709\u4efb\u4f55\u6863":""))
for(s=p.length,n=0;n<p.length;p.length===s||(0,A.i)(p),++n){i=p[n]
o=i.b.B()
l=i.c
l=l==null?"":" \u5230 "+l.B()
k=A.e([],g)
for(j=i.d,j=new A.b5(j,j.r,j.e,A.v(j).k("b5<1,2>"));j.m();){h=j.d
k.push(h.a+" "+A.di(h.b))}B.a.j(f,"  \u4ece "+o+l+"\uff1a"+B.a.A(k,"\uff0c"))}}else B.a.j(f,s+A.di(r))}}return f},
di(a){if(a==null)return"\u672a\u586b\u5199"
if(A.a5(a))return a?"\u662f":"\u5426"
if(a instanceof A.k)return a.B()
if(typeof a=="string")return a
return A.aH(a)},
dw:function dw(a,b,c,d){var _=this
_.b=a
_.c=b
_.d=c
_.e=d},
hi:function hi(a){this.a=a},
hg:function hg(a,b){this.a=a
this.b=b},
hh:function hh(a){this.a=a},
he:function he(a){this.a=a},
hf:function hf(a,b){this.a=a
this.b=b},
h5(a,b,c){var t=c.a
t=t.a?new A.k(t.J(0),c.b):c
if(t.n(0,$.dl())>=0||c.b.gan(0)>256)throw A.a(a.F(b,"E_OVERFLOW","\u8ba1\u7b97\u7ed3\u679c\u8d85\u51fa\u5141\u8bb8\u8303\u56f4\uff08\u7edd\u5bf9\u503c\u987b\u5c0f\u4e8e 10 \u7684 15 \u6b21\u65b9\u4e14\u7cbe\u5ea6\u6709\u9650\uff09"))
return c},
l1(a,b){return new A.b8(b,a,"literal",B.k,1+B.a.O(B.k,0,new A.Y(),u.S))},
fd(a,b,c,d){return new A.ar(b,c,d,a,"var",B.k,1+B.a.O(B.k,0,new A.Y(),u.S))},
l9(a,b){return new A.aB(b,a,"param",B.k,1+B.a.O(B.k,0,new A.Y(),u.S))},
lb(a,b,c){var t=A.e([c],u.I)
return new A.ba(b,c,a,"ref",t,1+B.a.O(t,0,new A.Y(),u.S))},
eh(a,b,c){return new A.bC(c,a,b,c,1+B.a.O(c,0,new A.Y(),u.S))},
ld(a,b){var t=A.e([b],u.I)
return new A.cn(b,a,"round_money",t,1+B.a.O(t,0,new A.Y(),u.S))},
kM(a,b,c,d){var t=A.e([c,d],u.I)
return new A.cb(c,d,a,b,t,1+B.a.O(t,0,new A.Y(),u.S))},
l2(a,b,c){return new A.cM(c,a,b,c,1+B.a.O(c,0,new A.Y(),u.S))},
l7(a,b){var t=A.e([b],u.I)
return new A.cS(b,a,"not",t,1+B.a.O(t,0,new A.Y(),u.S))},
kU(a,b){var t=A.e([b],u.I)
return new A.bG(b,a,"is_empty",t,1+B.a.O(t,0,new A.Y(),u.S))},
kT(a,b,c,d){var t=A.E(b,u.U)
B.a.u(t,c)
t.push(d)
return new A.cg(b,c,d,a,"if",t,1+B.a.O(t,0,new A.Y(),u.S))},
kG(a,b,c,d,e){var t=A.e([b],u.I)
B.a.u(t,d)
if(e!=null)t.push(e)
return new A.ca(b,c,d,e,a,"case",t,1+B.a.O(t,0,new A.Y(),u.S))},
l3(a,b,c,d){var t=A.e([c,d],u.I)
return new A.cN(b,c,d,a,"lookup",t,1+B.a.O(t,0,new A.Y(),u.S))},
ll(a,b,c,d){var t=A.e([b,c],u.I)
return new A.bu(b,c,d,a,"tier_pick",t,1+B.a.O(t,0,new A.Y(),u.S))},
lm(a,b,c,d){var t=A.e([b,c],u.I)
return new A.bS(b,c,d,a,"tiered",t,1+B.a.O(t,0,new A.Y(),u.S))},
lj(a,b,c,d,e){var t=A.e([b,c,d,e],u.I)
return new A.bR(b,c,d,e,a,"segmented",t,1+B.a.O(t,0,new A.Y(),u.S))},
jC(a,b,c){if(c instanceof A.aL)return c.b
if(c instanceof A.bJ)return c.e8().b
throw A.a(a.F(b,"E_TYPE","\u8fd9\u91cc\u9700\u8981\u96c6\u5408\uff0c\u5b9e\u9645\u662f"+A.aH(c)))},
lk(a,b,c,d){var t=A.e([b,c,d],u.I)
return new A.cp(b,c,d,a,"sum",t,1+B.a.O(t,0,new A.Y(),u.S))},
kP(a,b,c){var t=A.e([b,c],u.I)
return new A.cD(b,c,a,"count",t,1+B.a.O(t,0,new A.Y(),u.S))},
kS(a,b,c,d,e){var t=A.e([b,c,d,e],u.I)
return new A.cE(b,c,d,e,a,"group_sum",t,1+B.a.O(t,0,new A.Y(),u.S))},
kD(a,b,c,d,e){var t=A.e([b,c,d,e],u.I)
return new A.bn(b,c,d,e,a,"allocate",t,1+B.a.O(t,0,new A.Y(),u.S))},
ln(a,b){return new A.aX(b,a,"tiers",B.k,1+B.a.O(B.k,0,new A.Y(),u.S))},
dv:function dv(a,b,c,d,e,f,g,h,i){var _=this
_.a=a
_.b=b
_.c=c
_.d=d
_.e=0
_.f=e
_.r=f
_.w=g
_.x=h
_.y=i},
B:function B(){},
Y:function Y(){},
b8:function b8(a,b,c,d,e){var _=this
_.e=a
_.a=b
_.b=c
_.c=d
_.d=e},
ar:function ar(a,b,c,d,e,f,g){var _=this
_.e=a
_.f=b
_.r=c
_.a=d
_.b=e
_.c=f
_.d=g},
aB:function aB(a,b,c,d,e){var _=this
_.e=a
_.a=b
_.b=c
_.c=d
_.d=e},
ba:function ba(a,b,c,d,e,f){var _=this
_.e=a
_.f=b
_.a=c
_.b=d
_.c=e
_.d=f},
bC:function bC(a,b,c,d,e){var _=this
_.e=a
_.a=b
_.b=c
_.c=d
_.d=e},
cn:function cn(a,b,c,d,e){var _=this
_.e=a
_.a=b
_.b=c
_.c=d
_.d=e},
cb:function cb(a,b,c,d,e,f){var _=this
_.e=a
_.f=b
_.a=c
_.b=d
_.c=e
_.d=f},
cM:function cM(a,b,c,d,e){var _=this
_.e=a
_.a=b
_.b=c
_.c=d
_.d=e},
cS:function cS(a,b,c,d,e){var _=this
_.e=a
_.a=b
_.b=c
_.c=d
_.d=e},
bG:function bG(a,b,c,d,e){var _=this
_.e=a
_.a=b
_.b=c
_.c=d
_.d=e},
cg:function cg(a,b,c,d,e,f,g){var _=this
_.e=a
_.f=b
_.r=c
_.a=d
_.b=e
_.c=f
_.d=g},
ey:function ey(){},
ca:function ca(a,b,c,d,e,f,g,h){var _=this
_.e=a
_.f=b
_.r=c
_.w=d
_.a=e
_.b=f
_.c=g
_.d=h},
cN:function cN(a,b,c,d,e,f,g){var _=this
_.e=a
_.f=b
_.r=c
_.a=d
_.b=e
_.c=f
_.d=g},
bu:function bu(a,b,c,d,e,f,g){var _=this
_.e=a
_.f=b
_.r=c
_.a=d
_.b=e
_.c=f
_.d=g},
bS:function bS(a,b,c,d,e,f,g){var _=this
_.e=a
_.f=b
_.r=c
_.a=d
_.b=e
_.c=f
_.d=g},
bR:function bR(a,b,c,d,e,f,g,h){var _=this
_.e=a
_.f=b
_.r=c
_.w=d
_.a=e
_.b=f
_.c=g
_.d=h},
dr:function dr(){},
cp:function cp(a,b,c,d,e,f,g){var _=this
_.x=a
_.y=b
_.z=c
_.a=d
_.b=e
_.c=f
_.d=g},
f9:function f9(a,b,c){this.a=a
this.b=b
this.c=c},
cD:function cD(a,b,c,d,e,f){var _=this
_.x=a
_.y=b
_.a=c
_.b=d
_.c=e
_.d=f},
er:function er(a,b,c){this.a=a
this.b=b
this.c=c},
cE:function cE(a,b,c,d,e,f,g,h){var _=this
_.x=a
_.y=b
_.z=c
_.Q=d
_.a=e
_.b=f
_.c=g
_.d=h},
ex:function ex(a,b,c){this.a=a
this.b=b
this.c=c},
bn:function bn(a,b,c,d,e,f,g,h){var _=this
_.e=a
_.f=b
_.r=c
_.w=d
_.a=e
_.b=f
_.c=g
_.d=h},
ee:function ee(){},
ef:function ef(){},
eg:function eg(a,b){this.a=a
this.b=b},
aX:function aX(a,b,c,d,e){var _=this
_.e=a
_.a=b
_.b=c
_.c=d
_.d=e},
ev:function ev(a){this.a=a},
n2(e3,e4,e5){var t,s,r,q,p,o,n,m,l,k,j,i,h,g,f,e,d,c,b,a,a0,a1,a2,a3,a4,a5,a6,a7,a8,a9,b0,b1,b2,b3,b4,b5,b6,b7,b8,b9,c0,c1,c2,c3,c4,c5,c6,c7,c8,c9,d0,d1,d2="/input",d3="\u628a\u5173\u8bf7\u6c42",d4="mode",d5="E_REQUEST",d6=null,d7="passed",d8="failed",d9="version",e0="semantic",e1="previous",e2=A.u(e4,d2,d3)
A.D(e2,B.dP,d2,d3)
a0=A.A(e2,d4,d2,d3)
if(!B.B.C(a0))throw A.a(A.d(d5,"\u628a\u5173\u6a21\u5f0f\u300c"+a0+"\u300d\u4e0d\u652f\u6301\uff1b\u53ef\u9009\uff1a"+B.B.gM().A(0,"\u3001"),A.f(d2,d4),d6))
a1=A.A(e2,"channel",d2,d3)
if(!B.u.C(a1))throw A.a(A.d(d5,"\u4e0d\u8ba4\u8bc6\u7684\u6765\u6e90\u6e20\u9053\u300c"+a1+"\u300d\uff1b\u53ef\u9009\uff1a"+B.u.gM().A(0,"\u3001"),A.f(d2,"channel"),d6))
a2=a0==="official"
if(a2!==B.y.t(0,a1)){i=a2?"official \u6a21\u5f0f\u53ea\u7528\u4e8e "+B.y.A(0,"\u3001")+" \u6e20\u9053":B.y.A(0,"\u3001")+" \u6e20\u9053\u5fc5\u987b\u4f7f\u7528 official \u6a21\u5f0f"
throw A.a(A.d(d5,i,A.f(d2,d4),d6))}a2=A.hs(e2,"signatureVerified",d2,d3)
a3=u.d
t=A.e([],a3)
a4=A.e([],a3)
s=new A.hz(t,a4)
a5=u.J
r=A.e([],a5)
q=null
p=null
try{if(typeof e3=="string"){o=B.d.a_(e3).length
a6=o
a7=e5.a
if(typeof a6!=="number")return a6.cW()
if(a6>a7){a6=o
if(typeof a6!=="number")return a6.aV()
a7=A.d("E_LIMIT_SIZE","\u89c4\u5219\u5305\u5927\u5c0f "+B.q.cS(a6/1024,1)+" KB\uff0c\u8d85\u8fc7\u4e0a\u9650 "+(a7/1024|0)+" KB","",d6)
throw A.a(a7)}q=A.u(new A.ct(e3,"\u89c4\u5219\u5305",100).bi(),"","\u89c4\u5219\u5305")}else q=A.u(e3,"","\u89c4\u5219\u5305")}catch(a8){a6=A.aI(a8)
if(a6 instanceof A.I){n=a6
J.b0(r,n)}else throw a8}if(q!=null){a9=q.h(0,"id")
b0=q.h(0,"source")
if(typeof a9=="string"){a6=typeof b0=="string"?b0:d6
J.iA(r,A.jM(a1,a9,a2===!0,a6))}try{p=A.dP(q,e5)}catch(a8){a2=A.aI(a8)
if(a2 instanceof A.I){m=a2
J.b0(r,m)}else throw a8}J.iA(r,A.mv(q,p))}a2=J.c8(r)===0?d7:d8
s.$3("format",a2,r)
if(p==null){for(i=u.N,f=u.X,b1=0;b1<2;++b1)s.$4(B.aK[b1],"skipped",B.w,A.j(["note","\u89c4\u5219\u5305\u65e0\u6cd5\u52a0\u8f7d\uff0c\u672a\u6267\u884c"],i,f))
b2=d6}else{a2=u.N
a6=u.X
b2=A.j(["id",p.f,"name",p.r,"version",p.w,"language",1,"source",p.x,"scope",p.y,"contentHash",p.e,"computationDigest",A.aP(A.aR(B.d.a_(A.N(A.dj(p.d))))),"nodeCount",p.cx],a2,a6)
if(J.ed(p.ch))s.$4("tests",d8,B.w,A.j(["note","\u6ca1\u6709\u6d4b\u8bd5\u6837\u4f8b\uff0c\u89c1\u7b2c\u4e00\u9053\u7684\u95ee\u9898"],a2,a6))
else{b3=new A.es(A.o(a2,u.cJ),A.o(a2,u.bS),A.o(a2,u.cf),A.o(a2,u.q),A.a_(a2),A.o(a2,u.C))
b4=A.jT(p,b3,e5)
a7=A.e([],a5)
for(b5=0;b5<b4.length;++b5){b6=b4[b5]
if(!b6.b){b7=A.h(""+b5,"~","~0")
b8=A.h(b7,"/","~1")
b9=A.b7(B.h,!1,a2)
b9.$flags=3
a7.push(new A.I("E_TEST_FAILED","\u6d4b\u8bd5\u6837\u4f8b\u300c"+b6.a+"\u300d\u672a\u901a\u8fc7\uff1a"+b6.c,"/tests/"+b8,b9))}}c0=A.mE(p,b3)
b6=A.J(c0)
b7=b6.k("V<1>")
c1=A.E(new A.V(c0,b6.k("z(1)").a(new A.hA()),b7),b7.k("p.E"))
b6=A.J(c1)
B.a.u(a7,new A.R(c1,b6.k("I(1)").a(new A.hB()),b6.k("R<1,I>")))
b6=a7.length===0?d7:d8
b7=A.e([],a3)
for(c2=b4.length,b1=0;b1<b4.length;b4.length===c2||(0,A.i)(b4),++b1){c3=b4[b1]
b7.push(A.j(["name",c3.a,"passed",c3.b,"message",c3.c],a2,a6))}c2=c1.length
c4=c0.length
c5=A.e([],a3)
for(c6=c0.length,b1=0;b1<c0.length;c0.length===c6||(0,A.i)(c0),++b1){b5=c0[b1]
c7=b5.d
c5.push(A.j(["kind",b5.a,"path",b5.b,"description",b5.c,"covered",c7.length===0,"missing",c7],a2,a6))}s.$4("tests",b6,a7,A.j(["results",b7,"coverage",A.j(["passed",c2===0,"required",c4,"covered",c4-c2,"items",c5],a2,u.K)],a2,a6))}c8=new A.e7(p,A.e([],u.s)).aM()
s.$4("translation",d7,B.w,A.j(["lines",c8,"text",B.a.A(c8,"\n")],a2,a6))
a7=a0!=="user"
if(a7&&p.c==null)s.$3(e0,d8,A.e([A.d("E_SEMANTIC_PARAMS","\u5b98\u65b9\u89c4\u5219\u5305\u548c\u6295\u7a3f\u89c4\u5219\u5305\u5fc5\u987b\u5728\u9876\u5c42 semanticParams \u4e2d\u63d0\u4f9b\u4e00\u5957\u6709\u4ee3\u8868\u6027\u7684\u53c2\u6570\uff08\u4e0e params \u5199\u6cd5\u76f8\u540c\uff1a\u5e74\u7ea7\u8868\u81f3\u5c11\u5199\u4e00\u4e2a\u5e74\u7ea7\u5e76\u586b\u6ee1\u6bcf\u4e00\u5217\uff0c\u6863\u4f4d\u3001\u6bd4\u4f8b\u7b49\u90fd\u5199\u4e0a\u5b9e\u9645\u4f1a\u7528\u7684\u503c\uff09\uff0c\u5e73\u53f0\u8bed\u4e49\u6d4b\u8bd5\u96c6\u7528\u5b83\u8fd0\u884c\uff1b\u5b83\u4e0d\u53c2\u4e0e\u8ba1\u85aa","/semanticParams",d6)],a5))
else if(a7){c9=A.jU(p,e5,p.c)
a7=A.e([],a5)
for(b6=u.W.a(c9.h(0,"errors")),b7=b6.length,c2=u.f,b1=0;b1<b6.length;b6.length===b7||(0,A.i)(b6),++b1)a7.push(A.jv(c2.a(b6[b1])))
b6=a7.length===0?d7:d8
s.$4(e0,b6,a7,A.j(["version",c9.h(0,d9),"checks",c9.h(0,"checks")],a2,a6))}l=J.c7(e2,e1)
if(l!=null)try{k=typeof l=="string"?A.hW(l,e5):A.dP(l,e5)
j=A.jG(k,p)
i=A.e([],a5)
for(a7=u.W.a(J.c7(j,"errors")),b6=a7.length,b7=u.f,b1=0;b1<a7.length;a7.length===b6||(0,A.i)(a7),++b1){h=a7[b1]
J.b0(i,A.jv(b7.a(h)))}g=i
i=J.c8(g)===0?d7:d8
f=A.o(a2,a6)
for(a7=j,a7=new A.a7(a7,A.v(a7).k("a7<1,2>")).gv(0);a7.m();){b6=a7.d
b6.toString
e=b6
if(e.a!=="errors"&&e.a!=="passed")J.hF(f,e.a,e.b)}s.$4(d9,i,g,f)}catch(a8){i=A.aI(a8)
if(i instanceof A.I){d=i
s.$3(d9,d8,A.e([A.d("E_VERSION_PREVIOUS","\u4e0a\u4e00\u7248\u672c\uff08input.previous\uff09\u65e0\u6cd5\u52a0\u8f7d\uff1a"+d.gaf(),A.f(d2,e1),d6)],a5))}else throw a8}c=J.c7(e2,"trial")
if(c!=null)try{b=A.dR(p,d6,e5,J.c7(e2,"params"))
J.b0(t,A.j(["gate","trial","title","\u7b2c\u56db\u9053\uff1a\u8bd5\u7b97","status","passed","result",A.jV(b,c),"errors",B.n],a2,a6))}catch(a8){i=A.aI(a8)
if(i instanceof A.I){a=i
J.b0(t,A.j(["gate","trial","title","\u7b2c\u56db\u9053\uff1a\u8bd5\u7b97","status","failed","note","\u8bd5\u7b97\u5931\u8d25\u4e0d\u5f71\u54cd\u662f\u5426\u901a\u8fc7\u628a\u5173\uff0c\u8bf7\u68c0\u67e5\u8bd5\u7b97\u6570\u636e\u6216\u89c4\u5219","errors",A.e([a.aj()],a3)],a2,a6))}else throw a8}}d0=a4.length===0
i="\u89c4\u5219\u5305"+(b2==null?"":"\u300c"+A.l(b2.h(0,"name"))+"\u300d")
if(d0)i=i+"\u901a\u8fc7\u4e86\u5168\u90e8\u68c0\u67e5\uff08"+A.l(B.B.h(0,a0))+"\uff09\u3002"
else{f=a4.length
a2=A.e([],u.s)
for(b5=0;b5<a4.length;b5=d1){d1=b5+1
a2.push(""+d1+". "+A.l(a4[b5].h(0,"aiText")))}i=i+"\u672a\u901a\u8fc7\u68c0\u67e5\uff0c\u5171 "+f+" \u4e2a\u95ee\u9898\uff0c\u8bf7\u9010\u6761\u4fee\u6539\u540e\u91cd\u65b0\u63d0\u4ea4\uff1a\n"+B.a.A(a2,"\n")}return A.j(["accepted",d0,"mode",a0,"channel",a1,"package",b2,"gates",t,"problems",a4,"aiText",i],u.N,u.X)},
jv(a){var t,s,r,q,p=A.w(a.h(0,"code")),o=A.w(a.h(0,"message")),n=A.aO(a.h(0,"path"))
if(n==null)n=""
t=A.e([],u.s)
s=u.gq.a(a.h(0,"via"))
if(s==null)s=B.h
r=s.length
q=0
for(;q<s.length;s.length===r||(0,A.i)(s),++q)t.push(A.w(s[q]))
return A.d(p,o,n,t)},
mv(a,b){var t,s,r,q,p="/tests",o=null,n="E_TESTS_STAGE",m=a.h(0,"tests")
if(!u.j.b(m)||J.ed(m))return A.e([A.d("E_TESTS_MISSING","\u89c4\u5219\u5305\u6ca1\u6709\u6d4b\u8bd5\u6837\u4f8b\uff08tests\uff09\uff1b\u6bcf\u4e2a\u89c4\u5219\u5305\u90fd\u5fc5\u987b\u5199\u6d4b\u8bd5\u6837\u4f8b\uff0c\u81f3\u5c11\u8986\u76d6\u6bcf\u4e2a\u8ba1\u7b97\u9636\u6bb5\uff0c\u5e76\u5199\u660e\u9884\u671f\u91d1\u989d",p,o)],u.J)
if(b==null)return B.w
t=A.a_(u.u)
for(s=m.length,r=0;r<m.length;m.length===s||(0,A.i)(m),++r)t.j(0,A.jX(m[r]))
s=A.e([],u.J)
q=b.as
if(q.gaK(q)&&!t.t(0,"session")&&!t.t(0,"sessions"))s.push(A.d(n,"\u89c4\u5219\u5305\u6709\u5355\u8282\u8bfe\u9636\u6bb5\uff08session\uff09\uff0c\u4f46\u6ca1\u6709 session \u6216 sessions \u6d4b\u8bd5",p,o))
if(b.ax!=null&&!t.t(0,"period")&&!t.t(0,"month"))s.push(A.d(n,"\u89c4\u5219\u5305\u6709\u671f\u95f4\u9636\u6bb5\uff08period \u6216 monthly\uff09\uff0c\u4f46\u6ca1\u6709 period \u6216 month \u6d4b\u8bd5",p,o))
if(b.at.length!==0&&!t.t(0,"obligations"))s.push(A.d(n,"\u89c4\u5219\u5305\u6709\u5ef6\u8fdf\u6743\u76ca\uff08obligations \u6216 conversionReward\uff09\uff0c\u4f46\u6ca1\u6709 obligations \u6d4b\u8bd5",p,o))
return s},
hz:function hz(a,b){this.a=a
this.b=b},
hA:function hA(){},
hB:function hB(){},
jM(a,b,c,d){var t,s,r,q,p=null,o="/source"
if(!B.u.C(a))return A.e([A.d("E_REQUEST","\u4e0d\u8ba4\u8bc6\u7684\u6765\u6e90\u6e20\u9053\u300c"+a+"\u300d\uff1b\u53ef\u9009\uff1a"+B.u.gM().A(0,"\u3001"),"/input/channel",p)],u.J)
t=A.e([],u.J)
s=d==null
if(!s&&!B.dC.t(0,d))B.a.j(t,A.d("E_SCHEMA","source \u53ea\u80fd\u662f official \u6216 user\uff0c\u5b9e\u9645\u662f\u300c"+d+"\u300d",o,p))
r=B.a.gap(b.split(".")).toLowerCase()==="official"||d==="official"
if(B.y.t(0,a)){q=B.c.X(b,"official.")
if(!q||d!=="official"){s=s?"\u672a\u586b\u5199":d
q=q?o:"/id"
B.a.j(t,A.d("E_IDENTITY","\u5b98\u65b9\u89c4\u5219\u5305\u7684 id \u5fc5\u987b\u4ee5 official. \u5f00\u5934\uff0c\u5e76\u4e14 source \u5fc5\u987b\u662f official\uff08\u5f53\u524d id\u300c"+b+"\u300d\uff0csource\u300c"+s+"\u300d\uff09",q,p))}if(a==="official_catalog"&&!c)B.a.j(t,A.d("E_SIGNATURE","\u5b98\u65b9\u76ee\u5f55\u4e2d\u7684\u89c4\u5219\u5305\u6ca1\u6709\u901a\u8fc7\u670d\u52a1\u5668\u7b7e\u540d\u9a8c\u8bc1\uff08\u7b7e\u540d\u7f3a\u5931\u3001\u65e0\u6548\u3001\u5bc6\u94a5\u672a\u53d7\u4fe1\u4efb\u6216\u5df2\u64a4\u9500\uff09\uff0c\u4e0d\u80fd\u52a0\u8f7d","",p))}else if(r){s=B.u.h(0,a)
q=d==="official"?o:"/id"
B.a.j(t,A.d("E_IMPERSONATION","\u89c4\u5219\u5305\u81ea\u79f0\u5b98\u65b9\uff08id \u4ee5 official. \u5f00\u5934\u6216 source \u4e3a official\uff09\uff0c\u4f46\u6765\u81ea\u300c"+A.l(s)+"\u300d\uff1b\u5b98\u65b9\u89c4\u5219\u5305\u53ea\u80fd\u4ece\u670d\u52a1\u5668\u5b98\u65b9\u76ee\u5f55\u83b7\u53d6\u3002\u5982\u679c\u8fd9\u662f\u4f60\u81ea\u5df1\u7684\u89c4\u5219\uff0c\u8bf7\u628a source \u6539\u4e3a user\uff0c\u5e76\u53bb\u6389 id \u4e2d\u7684 official \u524d\u7f00",q,p))}return t},
n1(a,b,c,d){var t,s,r,q,p,o,n,m,l,k,j,i,h=null
if(!B.a7.t(0,b))throw A.a(A.d("E_REQUEST","\u53ea\u6709 "+B.a7.A(0,"\u3001")+" \u6e20\u9053\u9700\u8981\u51b3\u5b9a\u5bfc\u5165\u8eab\u4efd\uff1b\u5b98\u65b9\u76ee\u5f55\u4e0e\u540e\u53f0\u4e0a\u4f20\u7684\u89c4\u5219\u5305\u4f7f\u7528\u670d\u52a1\u5668\u53d1\u5e03\u7684 id","/input/channel",h))
t=a.f
s=A.jM(b,t,!1,a.x)
if(s.length!==0)throw A.a(B.a.gap(s))
r=A.J(c)
q=r.k("V<1>")
p=A.E(new A.V(c,r.k("z(1)").a(new A.hu(a)),q),q.k("p.E"))
if(b==="authored"){r=$.kt()
q=!(r.b.test(t)&&p.length!==0)
r=q}else r=!1
if(r){o=A.jA(d,c)
n="\u5df2\u4e3a\u81ea\u5236\u89c4\u5219\u5305\u5206\u914d ID "+o
m="assigned"}else{o=h
if(p.length===0){n=h
m="new"}else{r=A.J(p)
q=r.k("V<1>")
l=A.E(new A.V(p,r.k("z(1)").a(new A.hv(a)),q),q.k("p.E"))
k=new A.R(p,r.k("ah(1)").a(new A.hw()),r.k("R<1,ah>")).bX(0,new A.hx())
if(B.a.aa(l,new A.hy(a))){n="\u672c\u8d26\u53f7\u5df2\u6709\u5b8c\u5168\u76f8\u540c\u7684\u89c4\u5219\u5305\u300c"+a.r+"\u300d"+a.w+"\uff0c\u65e0\u9700\u91cd\u590d\u5bfc\u5165"
m="duplicate"}else if(l.length===0&&A.eR(a.w).n(0,k)>0){n="\u5c06\u4f5c\u4e3a\u89c4\u5219\u5305\u300c"+a.r+"\u300d\u7684\u65b0\u7248\u672c "+a.w+" \u4fdd\u5b58\uff08\u5df2\u6709\u6700\u9ad8\u7248\u672c "+k.p(0)+"\uff09"
m="upgrade"}else{o=A.jA(d,c)
n="\u672c\u8d26\u53f7\u5df2\u6709 ID \u4e3a "+t+" \u7684\u89c4\u5219\u5305\uff0c\u4f46\u5185\u5bb9\u4e0d\u540c\u4e14\u8fd9\u4e0d\u662f\u5b83\u7684\u65b0\u7248\u672c\uff1b\u5df2\u4f5c\u4e3a\u53e6\u4e00\u4efd\u89c4\u5219\u5305\u5bfc\u5165\uff08\u65b0 ID "+o+"\uff09\uff0c\u539f\u6709\u89c4\u5219\u5305\u4e0d\u53d7\u5f71\u54cd"
m="renamed"}}}j=a.e
r=o==null
if(!r){q=A.bK(a.d,u.N,u.X)
q.i(0,"id",o)
i=A.N(q)
j=A.aP(A.aR(B.d.a_(i)))}else i=h
q=A.o(u.N,u.X)
q.i(0,"action",m)
q.i(0,"packageId",r?t:o)
q.i(0,"originalId",t)
q.i(0,"version",a.w)
q.i(0,"name",a.r)
q.i(0,"channel",b)
q.i(0,"contentHash",j)
if(i!=null)q.i(0,"content",i)
if(n!=null)q.i(0,"notice",n)
return q},
jA(a,b){var t,s,r="E_REQUEST",q="/input/random"
if(a!=null){t=$.kj()
t=!t.b.test(a)}else t=!0
if(t)throw A.a(A.d(r,"\u9700\u8981\u5206\u914d\u65b0\u7684\u89c4\u5219\u5305 ID\uff1a\u8bf7\u63d0\u4f9b random\uff0832 \u4f4d\u5c0f\u5199\u5341\u516d\u8fdb\u5236\u5b89\u5168\u968f\u673a\u6570\uff09",q,null))
s="user."+a
if(B.a.aa(b,new A.h1(s)))throw A.a(A.d(r,"\u968f\u673a\u751f\u6210\u7684\u89c4\u5219\u5305 ID "+s+" \u4e0e\u5df2\u6709\u89c4\u5219\u5305\u91cd\u590d\uff0c\u8bf7\u6362\u4e00\u4e2a\u968f\u673a\u6570\u91cd\u8bd5",q,null))
return s},
b3:function b3(a,b,c){this.a=a
this.b=b
this.c=c},
hu:function hu(a){this.a=a},
hv:function hv(a){this.a=a},
hw:function hw(){},
hx:function hx(){},
hy:function hy(a){this.a=a},
h1:function h1(a){this.a=a},
N(a){var t,s=new A.al("")
A.aQ(s,a)
t=s.a
return t.charCodeAt(0)==0?t:t},
aQ(a,b){var t,s,r,q
if(b==null)a.a+="null"
else if(A.a5(b)){t=b?"true":"false"
a.a+=t}else if(b instanceof A.k){s=b.gaI()
if(s==null)A.ic(a,b.B())
else{t=b.ai(s)
a.a+=t}}else if(A.c2(b))a.a+=B.b.p(b)
else if(typeof b=="string")A.ic(a,b)
else if(u.j.b(b)){a.a+="["
for(r=0;r<b.length;++r){if(r>0)a.a+=","
A.aQ(a,b[r])}a.a+="]"}else if(u.r.b(b)){t=A.e([],u.s)
for(q=b.gM(),q=q.gv(q);q.m();)t.push(A.w(q.gq()))
B.a.W(t)
a.a+="{"
for(r=0;r<t.length;++r){if(r>0)a.a+=","
A.ic(a,t[r])
a.a+=":"
if(!(r<t.length))return A.b(t,r)
A.aQ(a,b.h(0,t[r]))}a.a+="}"}else throw A.a(A.bo("Unsupported JSON value: "+J.iC(b).p(0)))},
ic(a,b){var t,s,r,q=a.a+='"'
for(t=b.length,s=0;s<t;++s){r=b.charCodeAt(s)
switch(r){case 34:q+='\\"'
a.a=q
break
case 92:q+="\\\\"
a.a=q
break
case 8:q+="\\b"
a.a=q
break
case 12:q+="\\f"
a.a=q
break
case 10:q+="\\n"
a.a=q
break
case 13:q+="\\r"
a.a=q
break
case 9:q+="\\t"
a.a=q
break
default:if(r<32){a.a=q+"\\u"
q=B.c.ac(B.b.cR(r,16),4,"0")
q=a.a+=q}else{q=A.ak(r)
q=a.a+=q}}}a.a=q+'"'},
ct:function ct(a,b,c){var _=this
_.a=a
_.b=b
_.c=c
_.d=0},
mC(b5){var t,s,r,q,p,o,n,m,l,k,j,i,h,g,f,e,d,c,b,a,a0,a1="/input",a2="institution",a3="gradeRates",a4=null,a5="students",a6="~",a7="~0",a8="/",a9="~1",b0="\u5b66\u751f",b1="studentGradeKeys",b2="E_SCHEMA",b3="grade_level",b4=A.u(b5,a1,"\u65e7\u914d\u7f6e\u8f6c\u6362\u8bf7\u6c42")
A.D(b4,B.dB,a1,"\u65e7\u914d\u7f6e\u8f6c\u6362\u8bf7\u6c42")
t=A.u(b4.h(0,a2),A.f(a1,a2),"\u673a\u6784")
s=b4.h(0,a3)==null?B.n:A.X(b4.h(0,a3),A.f(a1,a3),a3)
r=A.e([],u.cc)
if(b4.h(0,a5)!=null){q=A.X(b4.h(0,a5),A.f(a1,a5),a5)
for(p=0;p<q.length;++p){o=A.h(a5,a6,a7)
n=A.h(o,a8,a9)
o=A.h(""+p,a6,a7)
m="/input/"+n+"/"+A.h(o,a8,a9)
if(!(p<q.length))return A.b(q,p)
l=A.u(q[p],m,b0)
A.D(l,B.dQ,m,b0)
B.a.j(r,new A.e6(A.A(l,"id",m,b0),A.F(l,"gradeKey",m,b0),A.b_(l.h(0,"customHourlyRate"),a4)))}}o=u.s
k=A.e([],o)
for(j=r.length,i=0;i<r.length;r.length===j||(0,A.i)(r),++i){h=r[i].b
if(h!=null)k.push(h)}if(b4.h(0,b1)!=null){q=A.X(b4.h(0,b1),A.f(a1,b1),b1)
for(p=0;p<q.length;++p){g=q[p]
if(typeof g!="string")throw A.a(A.d(b2,"studentGradeKeys \u5fc5\u987b\u662f\u6587\u672c\u6570\u7ec4",A.f(A.f(a1,b1),p),a4))
B.a.j(k,g)}}j=A.e([],u.gb)
for(p=0;p<s.length;++p){h=s[p]
f=A.h(a3,a6,a7)
n=A.h(f,a8,a9)
f=""+p
e=A.h(f,a6,a7)
h=A.u(h,"/input/"+n+"/"+A.h(e,a8,a9),"\u5e74\u7ea7\u4ef7\u683c\u884c")
e=A.h(a3,a6,a7)
n=A.h(e,a8,a9)
f=A.h(f,a6,a7)
d=A.h(f,a8,a9)
c=A.cw(h.h(0,b3))
if(c.length===0)A.K(A.d(b2,"\u5e74\u7ea7\u4ef7\u683c\u884c\u7f3a\u5c11 grade_level",A.f("/input/"+n+"/"+d,b3),a4))
b=A.b_(h.h(0,"sort_order"),a4)
f=A.cw(h.h(0,"grade_label"))
e=A.b_(h.h(0,"hourly_rate"),a4)
a=A.b_(h.h(0,"trial_rate"),$.G())
h=A.b_(h.h(0,"conversion_reward_hours"),a4)
a0=b==null?a4:b.bY()
j.push(new A.bh(c,f,e,a,h,a0==null?0:a0))}o=A.e([],o)
for(k=A.l0(k,u.N),k=A.i6(k,k.r,A.v(k).c),h=k.$ti.c;k.m();){f=k.d
o.push(f==null?h.a(f):f)}k=u.dU
return new A.fk(t,j,o,r,A.e([],k),A.e([],k)).aM()},
b_(a,b){var t
if(a instanceof A.k)return a
if(A.c2(a))return A.r(A.n(a),A.n(1))
if(typeof a=="number")return isFinite(a)?A.jB(B.q.p(a)):b
if(typeof a=="string"){t=A.jB(B.c.bp(a))
return t==null?b:t}return b},
jB(a){var t,s,r,q,p,o,n,m,l=null,k=$.ki().aC(a)
if(k==null)return l
t=k.b
s=t.length
if(2>=s)return A.b(t,2)
r=t[2]
if(r==null)r=""
if(3>=s)return A.b(t,3)
q=t[3]
if(q==null)q=""
s=r.length===0
if(s&&q.length===0)return l
p=A.r(A.jb((s?"0":r)+q,l),A.n(10).au(q.length))
if(4>=t.length)return A.b(t,4)
o=t[4]
n=A.aF(o==null?"0":o,l,l)
m=A.r(A.n(10).au(Math.abs(n)),l)
p=n>=0?p.l(0,m):p.aV(0,m)
if(1>=t.length)return A.b(t,1)
return t[1]==="-"?new A.k(p.a.J(0),p.b):p},
mm(a){var t
if(A.a5(a))return a
if(a instanceof A.k){t=a.a.n(0,$.Z())
return t!==0}if(A.c2(a))return a!==0
if(typeof a=="string")return a==="1"||a==="true"
return!1},
cw(a){if(a==null)return""
if(typeof a=="string")return a
return A.l(a)},
a2:function a2(a,b){this.a=a
this.b=b},
e6:function e6(a,b,c){this.a=a
this.b=b
this.c=c},
bh:function bh(a,b,c,d,e,f){var _=this
_.a=a
_.b=b
_.c=c
_.d=d
_.e=e
_.f=f},
bl:function bl(a,b){this.a=a
this.b=b},
fg:function fg(a,b,c){this.a=a
this.b=b
this.c=c},
fk:function fk(a,b,c,d,e,f){var _=this
_.a=a
_.b=b
_.c=c
_.d=d
_.e=e
_.f=f
_.w=_.r=$},
fl:function fl(){},
fm:function fm(){},
fp:function fp(a,b){this.a=a
this.b=b},
du:function du(a,b,c,d,e,f,g,h,i){var _=this
_.a=a
_.b=b
_.c=c
_.d=d
_.e=e
_.f=f
_.r=g
_.w=h
_.x=i},
eB(a,b,c,a0,a1,a2){var t,s,r,q,p,o,n,m,l="amount",k="when",j="detail",i="settlement",h="\u660e\u7ec6\u58f0\u660e",g=null,f="E_SCHEMA",e=u.N,d=A.bs(["lineId","line","amount","kind","when","reason","detail"],e)
if(a2)d.u(0,A.bs(["settlement","mode"],e))
d.u(0,a0)
A.D(a,d,b,h)
t=A.A(a,"lineId",b,h)
e=$.ko()
if(!e.b.test(t))throw A.a(A.d(f,"lineId\u300c"+t+"\u300d\u53ea\u80fd\u7531\u5b57\u6bcd\u5f00\u5934\uff0c\u5305\u542b\u5b57\u6bcd\u3001\u6570\u5b57\u3001\u4e0b\u5212\u7ebf\u3001\u70b9\u6216\u8fde\u5b57\u7b26\uff0c\u6700\u957f 64 \u4e2a\u5b57\u7b26",A.f(b,"lineId"),g))
s=A.A(a,"line",b,h)
r=A.F(a,"kind",b,h)
if(r==null)r="base"
if(!B.af.t(0,r))throw A.a(A.d(f,"\u660e\u7ec6\u7c7b\u578b\u300c"+r+"\u300d\u4e0d\u652f\u6301\uff1b\u53ef\u9009\uff1a"+B.af.A(0,"\u3001"),A.f(b,"kind"),g))
if(!a.C(l))throw A.a(A.d(f,"\u660e\u7ec6\u300c"+s+"\u300d\u7f3a\u5c11 amount",b,g))
if(a2){q=A.F(a,"mode",b,h)
if(q!=null&&!B.d9.t(0,q))throw A.a(A.d(f,"mode \u53ea\u80fd\u662f replace\uff08\u66ff\u4ee3\u6309\u8bfe\u8ba1\u85aa\uff09\u6216 add\uff08\u5728\u6309\u8bfe\u8ba1\u85aa\u4e4b\u5916\u53e6\u52a0\uff09",A.f(b,"mode"),g))
p=A.A(a,i,b,h)
if(a1&&p==="lock_on_month_end")p="lock_on_period_end"
if(!B.a8.t(0,p))throw A.a(A.d(f,"\u7ed3\u7b97\u65b9\u5f0f\u300c"+p+"\u300d\u4e0d\u652f\u6301\uff1b\u53ef\u9009\uff1a"+B.a8.A(0,"\u3001"),A.f(b,i),g))}else{q=g
p=q}o=a.h(0,"reason")
if(typeof o=="string"){n=g
m=o}else{n=o!=null?c.ao(o,A.f(b,"reason")):g
m=g}if(r!=="base"&&o==null)throw A.a(A.d(f,"\u300c"+r+"\u300d\u7c7b\u578b\u7684\u660e\u7ec6\u5141\u8bb8\u8d1f\u6570\uff0c\u5fc5\u987b\u5199\u660e reason\uff08\u539f\u56e0\uff09",b,g))
e=c.ao(a.h(0,l),A.f(b,l))
d=a.C(k)?c.ao(a.h(0,k),A.f(b,k)):g
return new A.aK(q,t,s,r,e,b,d,m,n,a.C(j)?c.ao(a.h(0,j),A.f(b,j)):g,p)},
ii(a,b){var t,s,r,q,p,o,n,m,l=a.r
if(l!=null){t=l.a
s=t.a7(b,"\u660e\u7ec6\u300c"+a.c+"\u300d\u7684 when \u6761\u4ef6")
r=b.d
if(r!=null)r.bf(t.a,s)
if(!s)return null}t=a.e.a
r="\u660e\u7ec6\u300c"+a.c
q=t.a5(b,r+"\u300d\u7684\u91d1\u989d")
if(q.a.a&&a.d==="base")throw A.a(b.F(t,"E_NEGATIVE",r+"\u300d\u91d1\u989d\u4e3a "+q.B()+"\uff1b\u666e\u901a\u660e\u7ec6\u4e0d\u80fd\u4e3a\u8d1f\u6570\uff0c\u53ea\u6709 kind \u4e3a adjustment\u3001deduction \u6216 reversal \u7684\u660e\u7ec6\u5141\u8bb8\u8d1f\u6570"))
p=q.ah(2)
o=p.a
o=o.a?new A.k(o.J(0),p.b):p
if(o.n(0,$.kr())>=0)throw A.a(b.F(t,"E_OVERFLOW",r+"\u300d\u91d1\u989d\u8d85\u51fa\u5141\u8bb8\u8303\u56f4"))
n=a.w
if(n==null){t=a.x
n=t==null?null:t.a.bk(b,r+"\u300d\u7684\u539f\u56e0")}t=a.y
if(t==null)m=null
else{t=t.a
b.R(t)
m=t.G(b)}return new A.dE(a,p,n,m)},
jW(a){var t,s,r,q,p,o,n,m,l,k,j,i=$.G()
for(t=a.length,s=0;s<a.length;a.length===t||(0,A.i)(a),++s){r=a[s].b
q=r.b
p=i.b
i=A.r(i.a.l(0,q).H(0,r.a.l(0,p)),p.l(0,q))}t=A.e([],u.d)
for(r=a.length,q=u.N,p=u.X,s=0;o=a.length,s<o;a.length===r||(0,A.i)(a),++s){n=a[s]
o=A.o(q,p)
m=n.a
o.i(0,"lineId",m.b)
o.i(0,"line",m.c)
o.i(0,"kind",m.d)
l=n.b
o.i(0,"amount",l.ai(2))
k=l.ah(2)
l=A.n(100)
j=k.b
if(j.c===0)A.K(B.m)
o.i(0,"amountFen",k.a.l(0,l.aO(j)).aN(0))
l=n.c
if(l!=null)o.i(0,"reason",l)
m=m.z
if(m!=null)o.i(0,"settlement",m)
m=n.d
if(m!=null)o.i(0,"detail",A.eb(m))
t.push(o)}r=A.o(q,q)
for(s=0;s<a.length;a.length===o||(0,A.i)(a),++s){n=a[s]
r.i(0,n.a.b,n.b.ai(2))}return A.j(["lines",t,"amounts",r,"total",i.ai(2),"totalFen",i.cQ().aN(0)],q,p)},
aK:function aK(a,b,c,d,e,f,g,h,i,j,k){var _=this
_.a=a
_.b=b
_.c=c
_.d=d
_.e=e
_.f=f
_.r=g
_.w=h
_.x=i
_.y=j
_.z=k},
dE:function dE(a,b,c,d){var _=this
_.a=a
_.b=b
_.c=c
_.d=d},
iS(b7,b8,b9,c0,c1){var t,s,r,q,p,o,n,m,l,k,j,i,h,g,f,e,d,c,b,a,a0,a1,a2="\u5ef6\u8fdf\u6743\u76ca\u58f0\u660e",a3="E_SCHEMA",a4=null,a5="value",a6="trigger",a7="\u89e6\u53d1\u6761\u4ef6",a8="when",a9="installments",b0="E_OBLIGATION_POLICY",b1="redeemAs",b2="pricingVersion",b3="expiry",b4="settlement",b5="cancelWhen",b6=new A.eQ(c1,b8)
A.D(b7,B.d1,b8,a2)
t=A.jS(b7,"id",b8,a2)
s=A.A(b7,"on",b8,a2)
if(!B.aa.t(0,s))throw A.a(A.d(a3,"\u6743\u76ca\u300c"+t+"\u300d\u7684 on \u5fc5\u987b\u662f "+B.aa.A(0,"\u3001")+" \u4e4b\u4e00",b6.$1("on"),a4))
r=A.A(b7,"unit",b8,a2)
if(r!=="hours"&&r!=="money")throw A.a(A.d(a3,"\u6743\u76ca\u300c"+t+"\u300d\u7684 unit \u5fc5\u987b\u662f hours \u6216 money",b6.$1("unit"),a4))
if(!b7.C(a5))throw A.a(A.d(a3,"\u6743\u76ca\u300c"+t+"\u300d\u7f3a\u5c11 value\uff08\u6743\u76ca\u503c\uff09",b8,a4))
q=b7.h(0,a6)
p=J.H(q,"immediate")
if(p){o=a4
n=o
m=1}else if(u.f.b(q)){l=b6.$1(a6)
A.D(q,B.db,l,a7)
n=A.A(q,"event",l,a7)
if(!B.ah.t(0,n))throw A.a(A.d(a3,"\u89e6\u53d1\u4e8b\u4ef6\u53ea\u80fd\u662f "+B.ah.A(0,"\u3001"),A.f(l,"event"),a4))
m=A.an(q,"nth",l,a7,1000,1)
if(m==null)m=1
o=q.C(a8)?b9.ao(q.h(0,a8),A.f(l,a8)):a4}else throw A.a(A.d(a3,"\u6743\u76ca\u300c"+t+'\u300d\u5fc5\u987b\u58f0\u660e trigger\uff1aimmediate \u6216 {"event": ..., "when": ..., "nth": N}',b6.$1(a6),a4))
k=A.an(b7,a9,b8,a2,1000,1)
if(k==null)k=1
if(p&&k!==1)throw A.a(A.d(a3,"\u7acb\u5373\u5151\u73b0\uff08immediate\uff09\u7684\u6743\u76ca\u53ea\u80fd\u4e00\u6b21\u5151\u73b0\uff0cinstallments \u5fc5\u987b\u4e3a 1",b6.$1(a9),a4))
j=A.an(b7,"maxPerEvent",b8,a2,1000,1)
if(!p&&j==null)throw A.a(A.d(b0,"\u6743\u76ca\u300c"+t+"\u300d\u5fc5\u987b\u58f0\u660e maxPerEvent\uff08\u4e00\u6b21\u4e8b\u4ef6\u6700\u591a\u5151\u73b0\u51e0\u9879\uff09",b8,a4))
i=A.A(b7,b1,b8,a2)
if(!c0.t(0,i))throw A.a(A.d(a3,"\u6743\u76ca\u300c"+t+"\u300d\u7684 redeemAs\u300c"+i+"\u300d\u4e0d\u662f\u5df2\u58f0\u660e\u7684 session \u5206\u652f",b6.$1(b1),a4))
h=A.A(b7,b2,b8,a2)
if(h!=="origin"&&h!=="current")throw A.a(A.d(a3,"pricingVersion \u5fc5\u987b\u662f origin\uff08\u6309\u521b\u5efa\u65f6\u89c4\u5219\uff09\u6216 current\uff08\u6309\u5151\u73b0\u65f6\u89c4\u5219\uff09",b6.$1(b2),a4))
g=b7.h(0,b3)
if(u.f.b(g)){A.D(g,B.dk,b6.$1(b3),b3)
f=A.an(g,"afterDays",b6.$1(b3),b3,3660,1)
if(f==null)throw A.a(A.d(a3,"expiry \u9700\u8981 afterDays",b6.$1(b3),a4))}else{if(!J.H(g,"never"))throw A.a(A.d(b0,"\u6743\u76ca\u300c"+t+'\u300d\u5fc5\u987b\u58f0\u660e expiry\uff1anever \u6216 {"afterDays": N}',b6.$1(b3),a4))
f=a4}e=u.N
d=A.o(e,e)
for(e=B.aR.gL(),c=e.$ti,e=new A.aN(e.a(),c.k("aN<1>")),c=c.c;e.m();){b=e.b
if(b==null)b=c.a(b)
a=b.a
a0=b7.h(0,a)
if(typeof a0!="string"||!b.b.t(0,a0))throw A.a(A.d(b0,"\u6743\u76ca\u300c"+t+"\u300d\u5fc5\u987b\u58f0\u660e "+a+"\uff08\u53ef\u9009\uff1a"+b.b.A(0,"\u3001")+"\uff09\uff1b\u5220\u9664\u6765\u6e90\u3001\u5b66\u751f\u6362\u673a\u6784\u3001\u89c4\u5219\u5347\u7ea7\u3001\u5230\u671f\u548c\u5df2\u7ed3\u7b97\u540e\u7684\u5904\u7406\u90fd\u4e0d\u80fd\u7559\u7ed9\u6846\u67b6\u731c\u6d4b",b6.$1(a),a4))
d.i(0,a,a0)}a1=b7.h(0,b4)
if(a1==null)a1="with_period"
if(typeof a1!="string"||!B.dz.t(0,a1))throw A.a(A.d(a3,"\u6743\u76ca\u300c"+t+"\u300d\u7684 settlement \u53ea\u80fd\u662f per_lesson\uff08\u5151\u73b0\u91d1\u989d\u50cf\u5355\u8282\u8bfe\u4e00\u6837\u7531\u8001\u5e08\u5355\u72ec\u7ed3\u7b97\uff09\u6216 with_period\uff08\u4e0d\u5355\u72ec\u7ed3\u7b97\uff0c\u968f\u6240\u5728\u671f\u95f4\u9501\u5b9a\u6216\u7ed3\u7b97\uff09\uff1b\u4e0d\u5199\u65f6\u4e3a with_period",b6.$1(b4),a4))
e=b7.C(a8)?b9.ao(b7.h(0,a8),b6.$1(a8)):a4
c=b9.ao(b7.h(0,a5),b6.$1(a5))
b=j==null?1:j
a=b7.C(b5)?b9.ao(b7.h(0,b5),b6.$1(b5)):a4
if(e!=null)B.aj.ak(e.b)
B.aj.ak(c.b)
if(o!=null)B.ai.ak(o.b)
if(a!=null)B.ai.ak(a.b)
return new A.dH(t,s,e,c,r,p,n,o,m,k,b,i,h,f,a,d,b8,a1)},
dH:function dH(a,b,c,d,e,f,g,h,i,j,k,l,m,n,o,p,q,r){var _=this
_.a=a
_.b=b
_.c=c
_.d=d
_.e=e
_.f=f
_.r=g
_.w=h
_.x=i
_.y=j
_.z=k
_.Q=l
_.as=m
_.at=n
_.ax=o
_.ay=p
_.ch=q
_.CW=r},
eQ:function eQ(a,b){this.a=a
this.b=b},
jP(a){var t=new A.ht(a),s=u.N,r=u.X
return A.j(["student",A.j(["id",a.h(0,"student.id"),"customHourlyRate",a.h(0,"student.customHourlyRate"),"fields",t.$1("student")],s,r),"grade",A.j(["key",a.h(0,"grade.key"),"label",a.h(0,"grade.label")],s,r),"institution",A.j(["id",a.h(0,"institution.id"),"fields",t.$1("institution")],s,r)],s,r)},
lC(a,b,c,d,e,f,g,h,i,j,k,l,m,n,o,p,q,r,s){return new A.aD(d,p,l,n,f,k,a,b,s,q,j,e,m,c,o,g,h,r,i==null?A.e([],u.d):i)},
lD(a,b){var t,s=u.T
s.a(a)
s.a(b)
t=a.r.n(0,b.r)
return t!==0?t:B.c.n(a.a,b.a)},
lE(b9,c0,c1){var t,s,r,q,p,o,n,m,l,k,j,i,h,g,f,e,d,c,b,a,a0,a1,a2,a3,a4,a5,a6,a7,a8,a9,b0,b1="\u5df2\u6709\u6743\u76ca",b2="templateId",b3=null,b4="expiresOn",b5="redemptions",b6="pricingContext",b7="createdDate",b8=A.u(b9,c0,b1)
A.D(b8,B.dR,c0,b1)
t=c1.e_(A.A(b8,b2,c0,b1),A.f(c0,b2))
s=new A.fs(b8,c0)
r=A.A(b8,"status",c0,b1)
if(!B.d5.t(0,r))throw A.a(A.d("E_INPUT","\u6743\u76ca\u72b6\u6001\u300c"+r+"\u300d\u4e0d\u652f\u6301",A.f(c0,"status"),b3))
for(q=t.Q,p=t.as,o=0;o<2;++o){n=B.aI[o]
m=b8.h(0,n)
l=n==="pricingVersion"?p:q
if(m!=null&&!J.H(m,l))throw A.a(A.d("E_INPUT","\u5df2\u6709\u6743\u76ca\u7684 "+n+" \u4e0e\u521b\u5efa\u5b83\u7684\u89c4\u5219\u4fee\u8ba2\u4e0d\u4e00\u81f4",A.f(c0,n),b3))}k=A.F(b8,b4,c0,b1)
j=A.e([],u.d)
if(b8.h(0,b5)!=null){i=A.X(b8.h(0,b5),A.f(c0,b5),b5)
for(h=u.N,g=u.X,f=c0+"/",e=0;e<i.length;++e){d=i[e]
c=A.h(b5,"~","~0")
b=A.h(c,"/","~1")
c=A.h(""+e,"~","~0")
a=A.u(d,f+b+"/"+A.h(c,"/","~1"),"\u5151\u73b0\u8bb0\u5f55")
d=A.aT(h,g)
d.u(0,a)
B.a.j(j,d)}}if(b8.h(0,b6)!=null){a0=A.f(c0,b6)
a1=A.u(b8.h(0,b6),a0,"\u8ba1\u4ef7\u8d44\u6599\u5feb\u7167")
A.D(a1,B.dc,a0,"\u8ba1\u4ef7\u8d44\u6599\u5feb\u7167")}else a1=b3
h=A.A(b8,"id",c0,b1)
g=A.A(b8,"sourceEventId",c0,b1)
f=A.F(b8,"studentId",c0,b1)
d=A.F(b8,"institutionId",c0,b1)
c=A.F(b8,"revisionId",c0,b1)
a2=A.ip(A.j(["pricingKey",b8.h(0,"created")],u.N,u.X),c0)
a3=A.cL(A.A(b8,b7,c0,b1),A.f(c0,b7),"\u65e5\u671f")
a4=A.A(b8,"unit",c0,b1)
a5=s.$1("total")
a6=s.$1("remaining")
a7=A.an(b8,"installments",c0,b1,b3,1)
if(a7==null)a7=1
a8=k==null?b3:A.cL(k,A.f(c0,b4),"\u65e5\u671f")
a9=A.an(b8,"redeemedCount",c0,b1,b3,0)
if(a9==null)a9=0
b0=A.an(b8,"triggerCount",c0,b1,b3,0)
if(b0==null)b0=0
return A.lC(a2,a3,a8,h,a7,d,a1,a9,j,a6,c,g,r,f,t,t.a,a5,b0,a4)},
eJ:function eJ(a,b,c,d){var _=this
_.a=a
_.b=b
_.c=c
_.d=d},
eP:function eP(){},
eL:function eL(a){this.a=a},
eM:function eM(a){this.a=a},
eN:function eN(a){this.a=a},
eO:function eO(a,b){this.a=a
this.b=b},
eK:function eK(a){this.a=a},
bf:function bf(a,b,c,d,e,f,g,h,i,j){var _=this
_.a=a
_.b=b
_.c=c
_.d=d
_.e=e
_.f=f
_.r=g
_.w=h
_.x=i
_.y=j
_.z=null},
ht:function ht(a){this.a=a},
aD:function aD(a,b,c,d,e,f,g,h,i,j,k,l,m,n,o,p,q,r,s){var _=this
_.a=a
_.b=b
_.c=c
_.d=d
_.e=e
_.f=f
_.r=g
_.w=h
_.x=i
_.y=j
_.z=k
_.Q=l
_.as=m
_.at=n
_.ax=o
_.ay=p
_.ch=q
_.CW=r
_.cx=s},
fs:function fs(a,b){this.a=a
this.b=b},
hW(a,b){var t=B.d.a_(a).length,s=b.a
if(t>s)throw A.a(A.d("E_LIMIT_SIZE","\u89c4\u5219\u5305\u5927\u5c0f "+B.q.cS(t/1024,1)+" KB\uff0c\u8d85\u8fc7\u4e0a\u9650 "+(s/1024|0)+" KB","",null))
return A.dP(new A.ct(a,"\u89c4\u5219\u5305",100).bi(),b)},
dP(g8,g9){var t,s,r,q,p,o,n,m,l,k,j,i,h,g,f,e,d,c,b,a,a0,a1,a2,a3,a4,a5,a6,a7,a8,a9,b0,b1,b2,b3,b4,b5,b6,b7,b8,b9,c0,c1,c2,c3,c4,c5,c6,c7,c8,c9,d0="\u89c4\u5219\u5305",d1=null,d2="E_SCHEMA",d3="/language",d4="parameters",d5="/parameters",d6="~0",d7="~1",d8="customFields",d9="/customFields",e0="\u81ea\u5b9a\u4e49\u5b57\u6bb5\u58f0\u660e",e1="definitions",e2="/definitions",e3="obligations",e4="conversionReward",e5="/conversionReward",e6="hours",e7="when",e8="maxPerEvent",e9="pricingVersion",f0="onSourceDeleted",f1="onStudentMoved",f2="keep",f3="onRuleUpgrade",f4="onExpired",f5="onSettled",f6="settlement",f7="periodDefinition",f8="period",f9="monthly",g0="E_UNKNOWN_LINE",g1="tests",g2="fixtures",g3="semanticParams",g4="/semanticParams",g5=A.u(g8,"",d0),g6=A.N(g5),g7=g9.a
if(B.d.a_(g6).length>g7)throw A.a(A.d("E_LIMIT_SIZE","\u89c4\u5219\u5305\u5927\u5c0f\u8d85\u8fc7\u4e0a\u9650 "+(g7/1024|0)+" KB","",d1))
if(!J.H(g5.h(0,"format"),"ttm-salary-rule"))throw A.a(A.d(d2,'format \u5fc5\u987b\u662f "ttm-salary-rule"',"/format",d1))
q=g5.h(0,"language")
g7=!0
if(q instanceof A.k){p=q.b.n(0,$.a9())
if(p===0){p=q.a
if(!p.a)g7=p.n(0,$.Z())===0}}if(g7)throw A.a(A.d(d2,"language \u5fc5\u987b\u662f\u6b63\u6574\u6570\uff08\u89c4\u5219\u8bed\u8a00\u7248\u672c\uff0c\u5f53\u524d\u4e3a 1\uff09",d3,d1))
if(!q.N(0,A.r(A.n(1),A.n(1))))throw A.a(A.d("E_LANGUAGE","\u89c4\u5219\u8bed\u8a00\u7248\u672c "+q.p(0)+" \u4e0d\u53d7\u652f\u6301\uff08\u672c\u5f15\u64ce\u652f\u6301 1\uff09\uff0c\u8bf7\u66f4\u65b0\u8f6f\u4ef6",d3,d1))
A.D(g5,B.dg,"",d0)
o=A.A(g5,"id","",d0)
g7=$.ks()
if(!g7.b.test(o))throw A.a(A.d(d2,"\u89c4\u5219\u5305 id\u300c"+o+"\u300d\u683c\u5f0f\u4e0d\u6b63\u786e\uff1a\u7531\u70b9\u5206\u9694\u7684\u82e5\u5e72\u6bb5\u7ec4\u6210\uff0c\u6bcf\u6bb5\u4ee5\u5b57\u6bcd\u6216\u6570\u5b57\u5f00\u5934\uff0c\u53ea\u542b\u5b57\u6bcd\u3001\u6570\u5b57\u3001\u4e0b\u5212\u7ebf\u548c\u8fde\u5b57\u7b26\uff0c\u603b\u957f\u4e0d\u8d85\u8fc7 128 \u4e2a\u5b57\u7b26\uff08\u4f8b\u5982 user.3f9a\u2026\uff09","/id",d1))
n=A.A(g5,"name","",d0)
m=A.A(g5,"version","",d0)
g7=$.iz()
if(!g7.b.test(m))throw A.a(A.d(d2,"\u7248\u672c\u53f7\u300c"+m+"\u300d\u5fc5\u987b\u662f\u300c\u4e3b.\u6b21.\u4fee\u300d\u4e09\u6bb5\u5f0f\uff0c\u6bcf\u6bb5\u4e3a\u4e0d\u5e26\u524d\u5bfc\u96f6\u7684\u6574\u6570\uff08\u4f8b\u5982 1.0.0\uff09","/version",d1))
l=A.F(g5,"scope","",d0)
if(l==null)l="institution"
if(l!=="institution"&&l!=="group")throw A.a(A.d(d2,"scope \u5fc5\u987b\u662f institution \u6216 group","/scope",d1))
g7=u.N
t=A.o(g7,u.cy)
if(g5.h(0,d4)!=null){k=A.X(g5.h(0,d4),d5,d4)
for(j=0;j<k.length;++j){p=k[j]
i=A.h(""+j,"~",d6)
h=A.l8(p,"/parameters/"+A.h(i,"/",d7),g9)
p=h.a
if(t.C(p))throw A.a(A.d(d2,"\u53c2\u6570\u300c"+p+"\u300d\u91cd\u590d\u58f0\u660e",A.f(d5,j),d1))
J.hF(t,p,h)}}p=u.k
g=A.o(g7,p)
if(g5.h(0,d8)!=null){k=A.X(g5.h(0,d8),d9,d8)
i=k.length
f=g9.f
if(i>f)throw A.a(A.d("E_LIMIT_FIELDS","\u81ea\u5b9a\u4e49\u5b57\u6bb5\u6709 "+i+" \u4e2a\uff0c\u8d85\u8fc7\u4e0a\u9650 "+f+" \u4e2a",d9,d1))
for(i=g.$ti.k("ad<2>"),f=i.k("z(p.E)"),e=i.k("V<p.E>"),d=o+":",j=0;j<k.length;++j){c=k[j]
b=A.h(""+j,"~",d6)
b="/customFields/"+A.h(b,"/",d7)
a=A.u(c,b,e0)
A.D(a,B.dG,b,e0)
a0=A.A(a,"key",b,e0)
c=$.ec()
if(!c.b.test(a0))A.K(A.d(d2,"\u81ea\u5b9a\u4e49\u5b57\u6bb5\u58f0\u660e\u7684\u300ckey\u300d\u53ea\u80fd\u7531\u5b57\u6bcd\u5f00\u5934\u3001\u5305\u542b\u5b57\u6bcd\u6570\u5b57\u548c\u4e0b\u5212\u7ebf\uff0c\u6700\u957f 64 \u4e2a\u5b57\u7b26\uff1a\u300c"+a0+"\u300d",A.f(b,"key"),d1))
a1=A.A(a,"owner",b,e0)
if(!B.G.t(0,a1))A.K(A.d(d2,"\u5b57\u6bb5\u300c"+a0+"\u300d\u7684 owner \u5fc5\u987b\u662f "+B.G.A(0,"\u3001")+" \u4e4b\u4e00",A.f(b,"owner"),d1))
a2=A.an(a,"schemaVersion",b,e0,d1,1)
if(a2==null)a2=1
a3=A.F(a,"label",b,e0)
if(a3==null)a3=a0
c=B.x.gM()
a4=A.hO(A.v(c).k("p.E"))
a4.u(0,c)
h=new A.cd(d+a0+":"+a2,a0,a1,a3,A.hX(a,b,"\u5b57\u6bb5\u300c"+a0+"\u300d",a4))
a5=a1+"."+a0
if(g.C(a5))throw A.a(A.d(d2,a1+" \u5b57\u6bb5\u300c"+a0+"\u300d\u91cd\u590d\u58f0\u660e",A.f(d9,j),d1))
a6=A.kV(new A.V(new A.ad(g,i),f.a(new A.eZ(h)),e),p)
if(a6!=null){g7=a6.c
if(0>=a0.length)return A.b(a0,0)
throw A.a(A.d("E_FIELD_OWNER_CONFLICT","\u81ea\u5b9a\u4e49\u5b57\u6bb5 key\u300c"+a0+"\u300d\u540c\u65f6\u58f0\u660e\u7ed9\u4e86 "+g7+" \u548c "+a1+"\uff1a\u5b57\u6bb5 ID \u4e3a\u300c\u89c4\u5219\u5305ID:key:schemaVersion\u300d\uff0c\u4e0d\u542b\u5f52\u5c5e\uff0c\u540c\u4e00\u89c4\u5219\u5305\u5185\u4e00\u4e2a key \u53ea\u80fd\u5c5e\u4e8e\u4e00\u79cd\u5f52\u5c5e\uff08student\u3001lesson\u3001institution\u3001period \u4e4b\u4e00\uff09\u3002\u8bf7\u7ed9\u5176\u4e2d\u4e00\u4e2a\u6539\u7528\u4e0d\u540c\u7684 key\uff0c\u4f8b\u5982\u300c"+a1+a0[0].toUpperCase()+B.c.V(a0,1)+"\u300d",A.f(A.f(d9,j),"key"),d1))}g.i(0,a5,h)}}a7=g5.h(0,e1)==null?B.e:A.u(g5.h(0,e1),e2,e1)
for(p=a7.gM(),p=p.gv(p);p.m();){i=p.gq()
f=$.ec()
if(!f.b.test(i))throw A.a(A.d(d2,"\u5b9a\u4e49\u540d\u300c"+i+"\u300d\u53ea\u80fd\u7531\u5b57\u6bcd\u5f00\u5934\uff0c\u5305\u542b\u5b57\u6bcd\u3001\u6570\u5b57\u548c\u4e0b\u5212\u7ebf",A.f(e2,i),d1))}p=A.e([],u.c)
a8=new A.ej(t,g,a7,g9,p,A.o(g7,u.dN),A.e([],u.s))
a8.ec()
a9=A.lh(g5.h(0,"session"),a8)
i=a9.gM()
b0=A.eD(i,A.v(i).k("p.E"))
b1=A.e([],u.fd)
if(g5.h(0,e3)!=null){k=A.X(g5.h(0,e3),"/obligations",e3)
for(j=0;j<k.length;++j){i=A.h(""+j,"~",d6)
b2="/obligations/"+A.h(i,"/",d7)
if(!(j<k.length))return A.b(k,j)
B.a.j(b1,A.iS(A.u(k[j],b2,"\u5ef6\u8fdf\u6743\u76ca\u58f0\u660e"),b2,a8,b0,B.C))}}if(g5.h(0,e4)!=null){g8=A.u(g5.h(0,e4),e5,e4)
A.D(g8,B.dV,e5,e4)
b3=A.A(g8,"timing",e5,e4)
if(b3!=="next_regular"&&b3!=="immediate")A.K(A.d(d2,"conversionReward.timing \u5fc5\u987b\u662f next_regular \u6216 immediate",A.f(e5,"timing"),d1))
if(!g8.C(e6))A.K(A.d(d2,"conversionReward \u7f3a\u5c11 hours",e5,d1))
i=A.o(g7,u.X)
i.i(0,"id","conversion_reward")
i.i(0,"on","trial_converted")
if(g8.C(e7))i.i(0,e7,g8.h(0,e7))
i.i(0,"value",g8.h(0,e6))
i.i(0,"unit",e6)
f=b3==="immediate"
i.i(0,"trigger",f?"immediate":A.j(["event","lesson_completed","when",A.j(["and",A.e([A.j(["==",A.e([A.j(["var","lesson.type"],g7,g7),"regular"],u.H)],g7,u.ew),A.j(["not",A.j(["var","lesson.noShow"],g7,g7)],g7,u.L)],u.ez)],g7,u.d3)],g7,u.K))
if(!f){f=g8.h(0,e8)
i.i(0,e8,f==null?$.is():f)}i.i(0,"redeemAs",e4)
i.i(0,e9,g8.h(0,e9))
f=g8.h(0,"expiry")
i.i(0,"expiry",f==null?"never":f)
f=g8.h(0,f0)
i.i(0,f0,f==null?"cancel":f)
f=g8.h(0,f1)
i.i(0,f1,f==null?f2:f)
f=g8.h(0,f3)
i.i(0,f3,f==null?f2:f)
f=g8.h(0,f4)
i.i(0,f4,f==null?"forfeit":f)
f=g8.h(0,f5)
i.i(0,f5,f==null?f2:f)
if(g8.C(f6))i.i(0,f6,g8.h(0,f6))
f=A.o(g7,g7)
for(e=new A.b6(i,i.r,i.e,i.$ti.k("b6<1>"));e.m();){d=e.d
c=d==="value"?e6:d
c=A.h(c,"~",d6)
f.i(0,d,"/conversionReward/"+A.h(c,"/",d7))}B.a.j(b1,A.iS(i,e5,a8,b0,f))}b4=A.a_(g7)
for(i=b1.length,b5=0;b5<b1.length;b1.length===i||(0,A.i)(b1),++b5){b6=b1[b5]
f=b6.a
if(!b4.j(0,f))throw A.a(A.d(d2,"\u5ef6\u8fdf\u6743\u76ca id\u300c"+f+"\u300d\u91cd\u590d\uff08conversionReward \u7f16\u8bd1\u540e\u7684 id \u4e3a conversion_reward\uff09",b6.ch,d1))}b7=g5.h(0,f7)!=null?A.la(g5.h(0,f7),"/periodDefinition"):d1
if(g5.h(0,f8)!=null&&g5.h(0,f9)!=null)throw A.a(A.d(d2,"period \u4e0e monthly\uff08\u517c\u5bb9\u7b80\u5199\uff09\u53ea\u80fd\u4e8c\u9009\u4e00","/monthly",d1))
if(g5.h(0,f9)!=null){if(b7==null)b7=B.cH
i=b7.a
if(i!=="calendar_month")throw A.a(A.d(d2,"monthly \u662f calendar_month \u7684\u517c\u5bb9\u7b80\u5199\uff0c\u4e0d\u80fd\u914d\u5408 "+i,"/periodDefinition/type",d1))
b8=A.lf(g5.h(0,f9),a8,b7)}else if(g5.h(0,f8)!=null){if(b7==null)throw A.a(A.d(d2,"\u58f0\u660e\u4e86 period \u9636\u6bb5\uff0c\u5fc5\u987b\u540c\u65f6\u58f0\u660e periodDefinition","/period",d1))
b8=A.lg(g5.h(0,f8),a8,b7)}else b8=d1
i=b8==null
if(!i)A.li(b8,l)
b9=A.o(g7,g7)
f=A.e([],u.a)
for(e=a9.gaq(),e=e.gv(e);e.m();)B.a.u(f,e.gq().b)
e=i?d1:b8.b
if(e!=null)B.a.u(f,e)
e=f.length
b5=0
for(;b5<f.length;f.length===e||(0,A.i)(f),++b5){c0=f[b5]
d=c0.b
c1=b9.h(0,d)
if(c1!=null)throw A.a(A.d("E_DUPLICATE_LINE","lineId\u300c"+d+"\u300d\u91cd\u590d\uff08\u5df2\u5728 "+c1+" \u4f7f\u7528\uff09\uff1b\u6bcf\u6761\u660e\u7ec6\u7684 lineId \u5728\u89c4\u5219\u5305\u5185\u5fc5\u987b\u552f\u4e00",A.f(c0.f,"lineId"),d1))
b9.i(0,d,c0.f)}g7=A.a_(g7)
for(f=a9.gaq(),f=f.gv(f);f.m();)for(e=f.gq().b,d=A.J(e),c=d.k("R<1,c>"),d=new A.R(e,d.k("c(1)").a(new A.f_()),c),d=new A.au(d,d.gD(0),c.k("au<a0.E>")),c=c.k("a0.E");d.m();){e=d.d
g7.j(0,A.w(e==null?c.a(e):e))}for(f=p.length,b5=0;b5<p.length;p.length===f||(0,A.i)(p),++b5){c2=p[b5]
e=c2.a
if(!g7.t(0,e))throw A.a(A.d(g0,"item.lines."+e+" \u5f15\u7528\u4e86\u4e0d\u5b58\u5728\u7684\u5355\u8282\u8bfe lineId",c2.b,c2.c))}p=i?d1:b8.c
if(p==null)p=B.aC
i=p.length
b5=0
for(;b5<p.length;p.length===i||(0,A.i)(p),++b5){c3=p[b5]
for(f=c3.b,e=f.length,c4=0;c4<f.length;f.length===e||(0,A.i)(f),++c4){c5=f[c4]
if(!g7.t(0,c5))throw A.a(A.d(g0,"\u66ff\u4ee3\u58f0\u660e\u5f15\u7528\u4e86\u4e0d\u5b58\u5728\u7684\u5355\u8282\u8bfe lineId\u300c"+c5+"\u300d",c3.c,d1))}}c6=g5.h(0,g1)==null?B.n:A.X(g5.h(0,g1),"/tests",g1)
g7=c6.length
p=g9.r
if(g7>p)throw A.a(A.d("E_LIMIT_TESTS","\u6d4b\u8bd5\u6837\u4f8b\u6709 "+g7+" \u6761\uff0c\u8d85\u8fc7\u4e0a\u9650 "+p+" \u6761","/tests",d1))
c7=g5.h(0,g2)==null?B.e:A.u(g5.h(0,g2),"/fixtures",g2)
s=g5.h(0,g3)
if(s!=null)try{A.iY(t,A.u(s,g4,g3),g9)}catch(c8){g7=A.aI(c8)
if(g7 instanceof A.I){r=g7
throw A.a(A.d(r.a,"semanticParams\uff1a"+r.b,B.c.cO(r.c,"/params",g4),d1))}else throw c8}c9=A.kR(g5.h(0,"explain"),a8,t)
g7=A.aP(A.aR(B.d.a_(g6)))
p=A.F(g5,"source","",d0)
i=a8.e
return new A.eW(c9,a8.ged(),u.b.a(s),g5,g7,o,n,m,p,l,t,g,a9,b1,b8,b7,c6,c7,i)},
lh(a1,a2){var t,s,r,q,p,o,n,m,l,k,j,i,h,g,f,e,d,c="/session",b="~0",a="~1",a0="lines"
if(a1==null)return B.aX
t=A.u(a1,c,"session")
s=B.i.gM()
A.D(t,A.eD(s,A.v(s).k("p.E")),c,"session")
r=A.o(u.N,u.b8)
for(s=t.gL(),s=s.gv(s),q=u.a;s.m();){p=s.gq()
o=p.a
n=A.h(o,"~",b)
m="/session/"+A.h(n,"/",a)
p=p.b
n=B.i.h(0,o)
n.toString
l=A.u(p,m,n)
k=A.e([],q)
if(l.C(a0)){p=B.i.h(0,o)
p.toString
A.D(l,B.d0,m,p)
p=l.h(0,a0)
n=A.h(a0,"~",b)
j=m+"/"
i=A.X(p,j+A.h(n,"/",a),a0)
for(h=0;h<i.length;++h){p=A.h(a0,"~",b)
g=A.h(p,"/",a)
p=A.h(""+h,"~",b)
f=j+g+"/"+A.h(p,"/",a)
if(!(h<i.length))return A.b(i,h)
B.a.j(k,A.eB(A.u(i[h],f,"\u660e\u7ec6\u58f0\u660e"),f,a2,B.j,!1,!1))}}else B.a.j(k,A.eB(l,m,a2,B.j,!1,!1))
e=new A.bU("\u5355\u8282\u8bfe"+A.l(B.i.h(0,o)),B.a6,B.F,o==="noShow")
for(p=k.length,d=0;d<k.length;k.length===p||(0,A.i)(k),++d)k[d].ak(e)
r.i(0,o,new A.cZ(o,k))}return r},
lg(a,b,c){var t,s,r,q,p,o,n,m,l,k,j="/period/lines",i="replaces",h="E_SCHEMA",g=A.u(a,"/period","period")
A.D(g,B.cZ,"/period","period")
t=A.X(g.h(0,"lines"),j,"period.lines")
s=A.e([],u.a)
for(r=0;r<t.length;++r){q=t[r]
p=""+r
o=A.h(p,"~","~0")
q=A.u(q,"/period/lines/"+A.h(o,"/","~1"),"\u660e\u7ec6\u58f0\u660e")
p=A.h(p,"~","~0")
s.push(A.eB(q,"/period/lines/"+A.h(p,"/","~1"),b,B.j,!1,!0))}n=A.e([],u.F)
if(g.h(0,i)!=null){m=A.X(g.h(0,i),"/period/replaces","period.replaces")
for(r=0;r<m.length;++r){q=m[r]
p=A.h(""+r,"~","~0")
B.a.j(n,A.j_(q,"/period/replaces/"+A.h(p,"/","~1"),b))}}if(n.length!==0){for(q=s.length,l=0;l<q;++l){k=s[l]
if(k.a==null)throw A.a(A.d(h,"\u671f\u95f4\u9636\u6bb5\u58f0\u660e\u4e86\u66ff\u4ee3\u6309\u8bfe\u8ba1\u85aa\uff08period.replaces\uff09\uff0c\u6bcf\u6761\u671f\u95f4\u660e\u7ec6\u90fd\u5fc5\u987b\u5199 mode\uff1areplace\uff08\u8fd9\u6761\u91d1\u989d\u66ff\u4ee3\u88ab\u66ff\u4ee3\u7684\u5355\u8282\u660e\u7ec6\uff09\u6216 add\uff08\u5728\u6309\u8bfe\u8ba1\u85aa\u4e4b\u5916\u53e6\u52a0\uff09",A.f(k.f,"mode"),null))}if(!B.a.aa(s,new A.eX()))throw A.a(A.d(h,"\u671f\u95f4\u9636\u6bb5\u58f0\u660e\u4e86\u66ff\u4ee3\u6309\u8bfe\u8ba1\u85aa\uff08period.replaces\uff09\uff0c\u81f3\u5c11\u8981\u6709\u4e00\u6761 mode \u4e3a replace \u7684\u671f\u95f4\u660e\u7ec6",j,null))}else for(q=s.length,l=0;l<q;++l){k=s[l]
if(k.a==="replace")throw A.a(A.d(h,"mode \u4e3a replace \u7684\u671f\u95f4\u660e\u7ec6\u9700\u8981\u5728 period.replaces \u4e2d\u58f0\u660e\u66ff\u4ee3\u54ea\u4e9b\u8bfe\u7684\u54ea\u4e9b\u5355\u8282\u660e\u7ec6",A.f(k.f,"mode"),null))}return new A.dK(c,s,n)},
lf(a,b,c){var t,s,r,q,p,o,n="E_SCHEMA",m="replaces",l=A.X(a,"/monthly","monthly"),k=A.e([],u.a),j=A.e([],u.F)
for(t=0;t<l.length;++t){s=A.h(""+t,"~","~0")
r="/monthly/"+A.h(s,"/","~1")
if(!(t<l.length))return A.b(l,t)
q=A.u(l[t],r,"\u660e\u7ec6\u58f0\u660e")
p=A.F(q,"mode",r,"\u660e\u7ec6\u58f0\u660e")
if(p==null)p="add"
if(p!=="add"&&p!=="replace")throw A.a(A.d(n,"mode \u53ea\u80fd\u662f add \u6216 replace",A.f(r,"mode"),null))
if(p==="replace"){if(q.h(0,m)==null)throw A.a(A.d(n,"mode \u4e3a replace \u7684\u660e\u7ec6\u5fc5\u987b\u5199 replaces\uff08\u66ff\u4ee3\u54ea\u4e9b\u8bfe\u7684\u54ea\u4e9b\u5355\u8282\u660e\u7ec6\uff09",r,null))
s=q.h(0,m)
o=A.h(m,"~","~0")
B.a.j(j,A.j_(s,r+"/"+A.h(o,"/","~1"),b))}else if(q.h(0,m)!=null)throw A.a(A.d(n,"\u53ea\u6709 mode \u4e3a replace \u7684\u660e\u7ec6\u624d\u80fd\u5199 replaces",A.f(r,m),null))
B.a.j(k,A.eB(q,r,b,B.dn,!0,!0))}return new A.dK(c,k,j)},
j_(a,b,c){var t,s,r,q,p,o="sessionLineIds",n="E_SCHEMA",m="when",l=A.u(a,b,"\u66ff\u4ee3\u58f0\u660e")
A.D(l,B.dv,b,"\u66ff\u4ee3\u58f0\u660e")
t=A.X(l.h(0,o),A.f(b,o),o)
s=J.cy(t)
if(s.ga0(t)||s.aa(t,new A.eY()))throw A.a(A.d(n,"sessionLineIds \u5fc5\u987b\u662f\u975e\u7a7a\u7684 lineId \u6587\u672c\u5217\u8868",A.f(b,o),null))
if(!l.C(m))throw A.a(A.d(n,"\u66ff\u4ee3\u58f0\u660e\u5fc5\u987b\u5199 when\uff08\u5bf9\u6bcf\u8282\u8bfe item \u5224\u65ad\u662f\u5426\u88ab\u66ff\u4ee3\uff09",b,null))
r=c.cG(l.h(0,m),A.f(b,m),"lessons")
s=A.e([],u.s)
for(q=t.length,p=0;p<t.length;t.length===q||(0,A.i)(t),++p)s.push(A.w(t[p]))
return new A.dN(r,s,b)},
li(a,b){var t,s,r,q=a.a,p=q.a==="calendar_month",o=u.N,n=A.bs(["period.key","period.start","period.end","period.type","period.timezone","period.events","institution.id"],o),m=b==="institution"
if(m)n.j(0,"period.lessons")
if(b==="group")n.u(0,A.bs(["period.groupLessons","group.id"],o))
if(p)n.j(0,"month.key")
if(p&&m)n.j(0,"month.lessons")
t=new A.bU("\u671f\u95f4\u9636\u6bb5",n,B.dH,!1)
for(o=a.b,n=o.length,q=q.c==null,s=0;s<o.length;o.length===n||(0,A.i)(o),++s){r=o[s]
r.ak(t)
if(r.z==="lock_on_period_end"&&q)throw A.a(A.d("E_SCHEMA","\u7ed3\u7b97\u65b9\u5f0f lock_on_period_end \u5fc5\u987b\u5728 periodDefinition \u4e2d\u58f0\u660e closeDelayDays\uff080\uff5e31 \u5929\uff09",A.f(r.f,"settlement"),null))}for(q=a.c,o=q.length,s=0;s<q.length;q.length===o||(0,A.i)(q),++s)t.ak(q[s].a.b)},
cZ:function cZ(a,b){this.a=a
this.b=b},
dN:function dN(a,b,c){this.a=a
this.b=b
this.c=c},
dK:function dK(a,b,c){this.a=a
this.b=b
this.c=c},
eW:function eW(a,b,c,d,e,f,g,h,i,j,k,l,m,n,o,p,q,r,s){var _=this
_.a=a
_.b=b
_.c=c
_.d=d
_.e=e
_.f=f
_.r=g
_.w=h
_.x=i
_.y=j
_.z=k
_.Q=l
_.as=m
_.at=n
_.ax=o
_.ay=p
_.ch=q
_.CW=r
_.cx=s},
eZ:function eZ(a){this.a=a},
f_:function f_(){},
eX:function eX(){},
eY:function eY(){},
hX(a,b,c,d){var t,s,r,q,p,o,n,m,l,k="E_SCHEMA",j=null,i="options",h=A.A(a,"type",b,c)
if(!d.t(0,h))throw A.a(A.d(k,c+"\u7684\u7c7b\u578b\u300c"+h+"\u300d\u4e0d\u652f\u6301\uff1b\u53ef\u9009\uff1a"+d.A(0,"\u3001"),A.f(b,"type"),j))
t=B.H.t(0,h)
s=A.an(a,"scale",b,c,10,0)
r=A.bA(a,"min",b,c)
q=A.bA(a,"max",b,c)
if(!t)p=s!=null||r!=null||q!=null
else p=!1
if(p)throw A.a(A.d(k,c+"\u53ea\u6709\u6570\u503c\u7c7b\u578b\u624d\u80fd\u8bbe\u7f6e scale\u3001min\u3001max",b,j))
if(h==="percent"){if(r==null)r=$.G()
if(q==null)q=$.k2()}if(r!=null&&q!=null&&r.n(0,q)>0)throw A.a(A.d(k,c+"\u7684 min \u4e0d\u80fd\u5927\u4e8e max",b,j))
if(h==="enum"){o=A.X(a.h(0,i),A.f(b,i),c+"\u7684 options")
n=A.e([],u.s)
for(m=0;m<o.length;++m){l=o[m]
if(typeof l!="string"||l.length===0||B.a.t(n,l))throw A.a(A.d(k,c+"\u7684\u9009\u9879\u5fc5\u987b\u662f\u4e92\u4e0d\u76f8\u540c\u7684\u975e\u7a7a\u6587\u672c",A.f(A.f(b,i),m),j))
B.a.j(n,l)}if(n.length===0)throw A.a(A.d(k,c+"\u81f3\u5c11\u9700\u8981\u4e00\u4e2a\u9009\u9879",A.f(b,i),j))}else{if(a.C(i))throw A.a(A.d(k,c+"\u53ea\u6709 enum \u7c7b\u578b\u624d\u80fd\u8bbe\u7f6e options",b,j))
n=j}return new A.bQ(h,s,r,q,n)},
l8(a,b,c){var t,s,r,q,p,o,n,m,l,k,j="\u53c2\u6570\u58f0\u660e",i="columns",h="fields",g="default",f=A.u(a,b,j)
A.D(f,B.dD,b,j)
t=A.jS(f,"key",b,j)
s=A.F(f,"label",b,j)
if(s==null)s=t
r=A.A(f,"type",b,j)
q=null
p=null
if(r==="grade_columns")o=A.iT(A.X(f.h(0,i),A.f(b,i),"\u5e74\u7ea7\u8868\u7684 columns"),A.f(b,i),B.ab)
else{if(r==="tiers"){if(f.h(0,h)!=null){n=A.o(u.N,u.cQ)
for(m=A.iT(A.X(f.h(0,h),A.f(b,h),"\u6863\u4f4d\u7684 fields"),A.f(b,h),B.ab),m=new A.P(m,m.r,m.e,A.v(m).k("P<2>"));m.m();){l=m.d
n.i(0,l.a,l.c)}p=n}}else q=A.hX(f,b,"\u53c2\u6570\u300c"+t+"\u300d",B.dL)
o=B.aY}k=new A.cU(t,s,r,q,o,p,!1,null)
if(!f.C(g))return k
return new A.cU(t,s,r,q,o,p,!0,k.aB(f.h(0,g),A.f(b,g),c))},
iT(a,b,c){var t,s,r,q,p,o,n,m="\u5217\u58f0\u660e",l="E_SCHEMA",k=A.o(u.N,u.A)
for(t=b+"/",s=0;s<a.length;++s){r=A.h(""+s,"~","~0")
q=t+A.h(r,"/","~1")
if(!(s<a.length))return A.b(a,s)
p=A.u(a[s],q,m)
A.D(p,B.d2,q,m)
o=A.A(p,"key",q,m)
r=$.ec()
if(!r.b.test(o))A.K(A.d(l,"\u5217\u58f0\u660e\u7684\u300ckey\u300d\u53ea\u80fd\u7531\u5b57\u6bcd\u5f00\u5934\u3001\u5305\u542b\u5b57\u6bcd\u6570\u5b57\u548c\u4e0b\u5212\u7ebf\uff0c\u6700\u957f 64 \u4e2a\u5b57\u7b26\uff1a\u300c"+o+"\u300d",A.f(q,"key"),null))
if(k.C(o))throw A.a(A.d(l,"\u5217\u300c"+o+"\u300d\u91cd\u590d\u58f0\u660e",q,null))
n=A.F(p,"label",q,m)
if(n==null)n=o
k.i(0,o,new A.bD(o,n,A.hX(p,q,"\u5217\u300c"+o+"\u300d",c)))}return k},
jN(a9,b0,b1,b2,b3){var t,s,r,q,p,o,n,m,l,k,j,i,h,g,f,e,d,c,b,a,a0,a1,a2,a3,a4=null,a5="E_TIER",a6=A.X(a9,b0,b3),a7=a6.length,a8=b1.d
if(a7>a8)throw A.a(A.d("E_LIMIT_TIERS",b3+"\u6709 "+a7+" \u6863\uff0c\u8d85\u8fc7\u4e0a\u9650 "+a8+" \u6863",b0,a4))
t=A.e([],u.c_)
for(a7=u.V,a8=b2!=null,s=b3+"\u7b2c ",r=u.N,q=u.X,p=b0+"/",o=b3+"\u7684\u7b2c ",n=0;n<a6.length;n=k){m=A.h(""+n,"~","~0")
l=p+A.h(m,"/","~1")
if(!(n<a6.length))return A.b(a6,n)
k=n+1
m=""+k
j=o+m
i=A.u(a6[n],l,j+" \u6863")
h=i.h(0,"from")
if(!(h instanceof A.k))throw A.a(A.d(a5,j+" \u6863\u7f3a\u5c11\u6570\u5b57 from",l,a4))
g=i.h(0,"to")
if(g!=null&&!(g instanceof A.k))throw A.a(A.d(a5,j+" \u6863\u7684 to \u5fc5\u987b\u662f\u6570\u5b57",A.f(l,"to"),a4))
f=A.o(r,q)
for(j=i.gL(),j=j.gv(j),e=l+"/",m=s+m+" \u6863\u7684\u300c";j.m();){d=j.gq()
c=d.a
if(c==="from"||c==="to")continue
b=A.h(c,"~","~0")
a=e+A.h(b,"/","~1")
if(a8){a0=b2.h(0,c)
if(a0==null)throw A.a(A.d(a5,b3+"\u6ca1\u6709\u58f0\u660e\u5b57\u6bb5\u300c"+c+"\u300d",a,a4))
f.i(0,c,a0.aB(d.b,a,m+c+"\u300d"))}else{a1=d.b
if(!(a1 instanceof A.k)&&typeof a1!="string"&&!A.a5(a1))throw A.a(A.d(a5,m+c+"\u300d\u5fc5\u987b\u662f\u6570\u5b57\u3001\u6587\u672c\u6216\u5e03\u5c14\u503c",a,a4))
f.i(0,c,a1)}}B.a.j(t,new A.dV(n,h,a7.a(g),f))}for(n=0;n<t.length;++n){a2=t[n]
a7=a2.c
if(a7!=null){a8=a2.b
a8=a7.a.l(0,a8.b).n(0,a8.a.l(0,a7.b))<=0}else a8=!1
if(a8)throw A.a(A.d(a5,s+(n+1)+" \u6863\u7684 to "+a7.B()+" \u5fc5\u987b\u5927\u4e8e from "+a2.b.B(),A.f(b0,n),a4))
if(n===0)continue
a7=n-1
if(!(a7>=0&&a7<t.length))return A.b(t,a7)
a3=t[a7]
a8=a2.b
r=a3.b
q=a8.a
p=a8.b
if(q.l(0,r.b).n(0,r.a.l(0,p))<=0)throw A.a(A.d(a5,s+(n+1)+" \u6863\u95e8\u69db "+a8.B()+" \u5fc5\u987b\u5927\u4e8e\u7b2c "+n+" \u6863\u95e8\u69db "+r.B()+"\uff08\u6863\u4f4d\u6309 from \u4e25\u683c\u9012\u589e\uff09",A.f(b0,n),a4))
r=a3.c
if(r!=null&&r.a.l(0,p).n(0,q.l(0,r.b))>0)throw A.a(A.d(a5,s+n+" \u6863\u7684 to "+r.B()+" \u4e0e\u7b2c "+(n+1)+" \u6863\uff08from "+a8.B()+"\uff09\u91cd\u53e0",A.f(b0,a7),a4))}return new A.ae(t)},
iY(a,b,c){var t,s,r,q,p,o,n,m,l=b==null?B.e:A.u(b,"/params","\u53c2\u6570")
for(t=l.gM(),t=t.gv(t);t.m();){s=t.gq()
if(!a.C(s))throw A.a(A.d("E_PARAM_UNKNOWN","\u89c4\u5219\u5305\u6ca1\u6709\u58f0\u660e\u53c2\u6570\u300c"+s+"\u300d",A.f("/params",s),null))}t=u.N
s=u.X
r=A.o(t,s)
q=A.o(t,s)
for(t=new A.P(a,a.r,a.e,A.v(a).k("P<2>"));t.m();){s=t.d
p=s.a
if(l.C(p)){o=l.h(0,p)
n=A.h(p,"~","~0")
m=s.aB(o,"/params/"+A.h(n,"/","~1"),c)
if(m==null)continue
r.i(0,p,m)}else if(s.r&&s.w!=null)r.i(0,p,s.w)
else continue
q.i(0,p,A.eb(r.h(0,p)))}return new A.eV(r,q)},
bQ:function bQ(a,b,c,d,e){var _=this
_.a=a
_.b=b
_.c=c
_.d=d
_.e=e},
bD:function bD(a,b,c){this.a=a
this.b=b
this.c=c},
cU:function cU(a,b,c,d,e,f,g,h){var _=this
_.a=a
_.b=b
_.c=c
_.d=d
_.e=e
_.f=f
_.r=g
_.w=h},
eV:function eV(a,b){this.a=a
this.b=b},
cd:function cd(a,b,c,d,e){var _=this
_.a=a
_.b=b
_.c=c
_.d=d
_.e=e},
la(a,b){var t,s,r,q,p,o,n,m,l,k,j="periodDefinition",i="E_SCHEMA",h=null,g="timezone",f="weekStart",e="startDay",d={},c=A.u(a,b,j)
A.D(c,B.d3,b,j)
t=d.a=A.A(c,"type",b,j)
s=t==="monthly"?d.a="calendar_month":t
if(!B.ac.t(0,s))throw A.a(A.d(i,"\u671f\u95f4\u7c7b\u578b\u300c"+s+"\u300d\u4e0d\u652f\u6301\uff1b\u53ef\u9009\uff1a"+B.ac.A(0,"\u3001"),A.f(b,"type"),h))
r=A.A(c,g,b,j)
if(r!=="account_frozen"){q=$.hE()
q=!q.b.test(r)}else q=!1
if(q)throw A.a(A.d(i,"\u65f6\u533a\u300c"+r+"\u300d\u5e94\u4e3a account_frozen \u6216 IANA \u65f6\u533a\u540d\uff08\u5982 Asia/Shanghai\uff09",A.f(b,g),h))
p=A.an(c,"closeDelayDays",b,j,31,0)
q=new A.eU(d,c,b)
if(s==="calendar_week"){o=A.F(c,f,b,j)
n=B.a.aJ(B.r,o==null?B.a.gap(B.r):o)
if(n<0)throw A.a(A.d(i,"weekStart \u5fc5\u987b\u662f "+B.a.A(B.r,"\u3001")+" \u4e4b\u4e00",A.f(b,f),h))
m=n+1}else{q.$1(f)
m=h}if(d.a==="fixed_cycle"){l=A.an(c,e,b,j,31,1)
if(l==null)throw A.a(A.d(i,"fixed_cycle \u5fc5\u987b\u58f0\u660e startDay\uff081\uff5e31\uff09",b,h))}else{q.$1(e)
l=h}if(d.a==="rolling_days"){k=A.an(c,"days",b,j,366,1)
if(k==null)throw A.a(A.d(i,"rolling_days \u5fc5\u987b\u58f0\u660e days\uff081\uff5e366\uff09",b,h))}else{q.$1("days")
k=h}return new A.dJ(d.a,r,p,m,l,k)},
bN:function bN(a,b,c,d,e){var _=this
_.a=a
_.b=b
_.c=c
_.d=d
_.e=e},
dJ:function dJ(a,b,c,d,e,f){var _=this
_.a=a
_.b=b
_.c=c
_.d=d
_.e=e
_.f=f},
eU:function eU(a,b,c){this.a=a
this.b=b
this.c=c},
eT:function eT(a,b,c){this.a=a
this.b=b
this.c=c},
hU(a,b){return new A.k(a,b)},
r(a,b){var t,s,r=b==null?$.a9():b,q=r.n(0,$.Z())
if(q===0)throw A.a(A.bo("denominator is zero"))
if(r.a){t=a.J(0)
r=r.J(0)}else t=a
s=t.cV(0,r)
if(s.n(0,$.a9())>0){t=t.al(0,s)
r=r.al(0,s)}return new A.k(t,r)},
cm(a,b){return A.r(A.n(a),A.n(b))},
aW(a){var t,s,r,q,p,o,n=$.k1()
if(!n.b.test(a))return null
t=B.c.X(a,"-")
s=t?B.c.V(a,1):a
r=B.c.aJ(s,".")
n=r<0
q=n?s:B.c.a8(s,0,r)
p=n?"":B.c.V(s,r+1)
o=A.jb(q+p,null)
if(t)o=o.J(0)
return A.r(o,A.n(10).au(p.length))},
k:function k(a,b){this.a=a
this.b=b},
jU(a,b,c){var t,s,r,q=null
try{q=A.dR(a,null,b,c==null?a.c:c)}catch(s){r=A.aI(s)
if(r instanceof A.I){t=r
return A.j(["version","ttm-semantic-suite@2","passed",!1,"checks",B.n,"errors",A.e([A.d("E_SEMANTIC_PARAMS","\u5e73\u53f0\u8bed\u4e49\u6d4b\u8bd5\u65e0\u6cd5\u4f7f\u7528\u8fd9\u4efd\u53c2\u6570\uff1a"+t.b,t.c,null).aj()],u.d)],u.N,u.X)}else throw s}return A.lF(q).aM()},
lF(a){var t,s,r,q,p=u.N,o=A.o(p,u.g0)
for(t=B.f.gM(),t=t.gv(t),s=u.J,r=u.S;t.m();){q=t.gq()
o.i(0,q,new A.e_(q,A.e([],s),A.o(p,r)))}return new A.ft(a,o)},
e_:function e_(a,b,c){var _=this
_.a=a
_.b=b
_.d=_.c=0
_.e=!1
_.f=c},
fj:function fj(){},
ft:function ft(a,b){var _=this
_.a=a
_.b=$
_.c=b
_.r=_.f=_.e=_.d=$},
fL:function fL(){},
fM:function fM(){},
fN:function fN(a,b){this.a=a
this.b=b},
fO:function fO(a,b){this.a=a
this.b=b},
fP:function fP(a,b){this.a=a
this.b=b},
fx:function fx(a){this.a=a},
fu:function fu(a,b,c){this.a=a
this.b=b
this.c=c},
fv:function fv(a,b,c){this.a=a
this.b=b
this.c=c},
fw:function fw(a,b,c){this.a=a
this.b=b
this.c=c},
fD:function fD(a,b,c,d){var _=this
_.a=a
_.b=b
_.c=c
_.d=d},
fE:function fE(a,b){this.a=a
this.b=b},
fQ:function fQ(a){this.a=a},
fR:function fR(){},
fC:function fC(a,b){this.a=a
this.b=b},
fJ:function fJ(a,b){this.a=a
this.b=b},
fI:function fI(a,b,c){this.a=a
this.b=b
this.c=c},
fK:function fK(a,b){this.a=a
this.b=b},
fG:function fG(a,b,c){this.a=a
this.b=b
this.c=c},
fH:function fH(a,b,c,d){var _=this
_.a=a
_.b=b
_.c=c
_.d=d},
fF:function fF(a){this.a=a},
fB:function fB(a){this.a=a},
fy:function fy(a,b){this.a=a
this.b=b},
fz:function fz(a,b){this.a=a
this.b=b},
fA:function fA(a,b,c){this.a=a
this.b=b
this.c=c},
jT(a,b,c){var t,s,r,q,p,o,n,m,l,k=A.e([],u.fx)
for(p=a.ch,o=0;o<p.length;++o){n=A.h(""+o,"~","~0")
t="/tests/"+A.h(n,"/","~1")
if(!(o<p.length))return A.b(p,o)
s=A.u(p[o],t,"\u6d4b\u8bd5\u6837\u4f8b")
m=A.F(s,"name",t,"\u6d4b\u8bd5\u6837\u4f8b")
r=m==null?"\u7b2c "+(o+1)+" \u6761":m
try{J.b0(k,A.mq(a,s,t,r,c,b))}catch(l){n=A.aI(l)
if(n instanceof A.I){q=n
J.b0(k,new A.aC(r,!1,q.gaf()))}else throw l}}return k},
jX(a){var t,s,r,q
if(!u.f.b(a))return null
t=a.gM()
s=A.v(t)
r=s.k("V<p.E>")
q=A.E(new A.V(t,s.k("z(p.E)").a(B.v.gb7(B.v)),r),r.k("p.E"))
return q.length===1?B.a.gaz(q):null},
mq(a0,a1,a2,a3,a4,a5){var t,s,r,q,p,o,n,m,l,k,j,i,h,g,f,e,d,c,b="expect",a=A.bs(["name","params","expect","expectError","description"],u.N)
a.u(0,B.v)
A.D(a1,a,a2,"\u6d4b\u8bd5\u6837\u4f8b")
a=a1.gM()
o=A.v(a)
n=o.k("V<p.E>")
m=A.E(new A.V(a,o.k("z(p.E)").a(B.v.gb7(B.v)),n),n.k("p.E"))
if(m.length!==1)throw A.a(A.d("E_TEST","\u6d4b\u8bd5\u6837\u4f8b\u5fc5\u987b\u4e14\u53ea\u80fd\u5305\u542b session\u3001sessions\u3001period\u3001month\u3001obligations \u4e4b\u4e00",a2,null))
t=B.a.gaz(m)
s=A.F(a1,"expectError",a2,"\u6d4b\u8bd5\u6837\u4f8b")
if(s==null===(a1.h(0,b)==null))throw A.a(A.d("E_TEST","\u6d4b\u8bd5\u6837\u4f8b\u5fc5\u987b\u4e8c\u9009\u4e00\u5199 expect \u6216 expectError",a2,null))
r=null
try{q=A.dR(a0,a5,a4,a1.h(0,"params"))
r=A.mp(q,t,a1.h(0,t),A.f(a2,t))}catch(l){a=A.aI(l)
if(a instanceof A.I){p=a
if(s!=null){a=p.a===s?new A.aC(a3,!0,"\u6309\u9884\u671f\u62a5\u9519 "+p.a):new A.aC(a3,!1,"\u9884\u671f\u62a5\u9519 "+s+"\uff0c\u5b9e\u9645\u62a5\u9519 "+p.a+"\uff1a"+p.b)
return a}throw l}else throw l}if(s!=null)return new A.aC(a3,!1,"\u9884\u671f\u62a5\u9519 "+s+"\uff0c\u5b9e\u9645\u8ba1\u7b97\u6210\u529f")
k=A.u(a1.h(0,b),A.f(a2,b),b)
j=A.e([],u.s)
switch(t){case"sessions":a=u.f
i=a.a(J.c7(r,"byLesson"))
o=u.r
n=A.o(u.cp,o)
for(h=u.W.a(J.c7(r,"lessons")),g=h.length,f=0;f<h.length;h.length===g||(0,A.i)(h),++f){e=o.a(h[f])
n.i(0,e.h(0,"lessonId"),e)}for(o=k.gL(),o=o.gv(o),h=a2+"/";o.m();){g=o.gq()
e=g.a
d=n.h(0,e)
if(d==null||i.h(0,e)==null){B.a.j(j,"\u6ca1\u6709\u8bfe\u6b21\u300c"+e+"\u300d\u7684\u8ba1\u4ef7\u7ed3\u679c")
continue}g=g.b
c=A.h(b,"~","~0")
A.js(A.u(g,h+A.h(c,"/","~1"),"\u8bfe\u6b21\u9884\u671f"),a.a(d),j,e+".")}break
case"obligations":A.lY(k,r,j)
break
default:A.js(k,r,j,"")}return j.length===0?new A.aC(a3,!0,"\u901a\u8fc7"):new A.aC(a3,!1,B.a.A(j,"\uff1b"))},
mp(a,b,c,d){var t,s,r,q,p,o,n,m,l="timezone",k="Asia/Shanghai",j="month \u6d4b\u8bd5\u8f93\u5165",i="date"
switch(b){case"session":return a.aE(c)
case"sessions":return a.av(c)
case"obligations":return a.aL(c)
case"period":t=A.bK(A.u(c,d,"period \u6d4b\u8bd5\u8f93\u5165"),u.N,u.X)
if(t.h(0,l)==null)t.i(0,l,k)
return a.aR(t)
default:s=A.u(c,d,j)
A.D(s,B.d_,d,j)
r=u.N
q=u.X
p=A.o(r,q)
for(o=s.gL(),o=o.gv(o);o.m();){n=o.gq()
m=n.a
if(m!=="key"&&m!=="date")p.i(0,m,n.b)}r=A.o(r,q)
if(s.h(0,"key")!=null)r.i(0,"key",s.h(0,"key"))
if(s.h(0,i)!=null)r.i(0,i,s.h(0,i))
p.i(0,"period",r)
r=s.h(0,l)
p.i(0,l,r==null?k:r)
return a.aR(p)}},
js(a,b,c,d){var t,s,r,q,p,o,n,m,l,k,j,i,h=A.e([],u.d)
for(t=u.W.a(b.h(0,"lines")),s=t.length,r=u.f,q=0;q<t.length;t.length===s||(0,A.i)(t),++q)h.push(r.a(t[q]))
for(t=a.gL(),t=t.gv(t),s=u.cS,r=u.aP,p=u.gq;t.m();){o=t.gq()
n=o.a
if(n==="$total")m=A.w(b.h(0,"total"))
else if(n==="$replacedCount"){l=p.a(b.h(0,"replaced"))
k=l==null?null:l.length
if(k==null)k=0
A.jt(d+n,o.b,A.r(A.n(k),A.n(1)).ai(2),c)
continue}else{j=new A.V(h,s.a(new A.h0(o)),r)
if(!j.gv(0).m())m=null
else{i=j.gv(0)
if(!i.m())A.K(A.bH())
m=A.w(J.c7(i.gq(),"amount"))}}A.jt(d+n,o.b,m,c)}},
jt(a,b,c,d){var t
if(b==null){if(c!=null)B.a.j(d,"\u300c"+a+"\u300d\u9884\u671f\u6ca1\u6709\u8fd9\u6761\u660e\u7ec6\uff0c\u5b9e\u9645 "+c)
return}if(!(b instanceof A.k)){B.a.j(d,"\u300c"+a+"\u300d\u7684\u9884\u671f\u503c\u5fc5\u987b\u662f\u6570\u5b57")
return}if(c==null){B.a.j(d,"\u300c"+a+"\u300d\u9884\u671f "+b.B()+"\uff0c\u5b9e\u9645\u6ca1\u6709\u8fd9\u6761\u660e\u7ec6")
return}t=A.aW(c)
if(!t.N(0,b))B.a.j(d,"\u300c"+a+"\u300d\u9884\u671f "+b.B()+"\uff0c\u5b9e\u9645 "+t.B())},
lY(a,b,c){var t,s,r,q,p,o,n,m,l,k,j,i,h,g=u.f,f=g.a(b.h(0,"byId"))
for(t=a.gL(),t=t.gv(t),s=u.b,r=u.W;t.m();){q=t.gq()
p=q.a
if(p==="$redemptions"){o=r.a(b.h(0,"redemptions")).length
q=q.b
if(q instanceof A.k){p=A.r(A.n(o),A.n(1))
n=!1
m=q.a.n(0,p.a)
if(m===0)p=q.b.n(0,p.b)===0
else p=n
p=!p}else p=!0
if(p)B.a.j(c,"\u5151\u73b0\u6b21\u6570\u9884\u671f "+A.l(q)+"\uff0c\u5b9e\u9645 "+o)
continue}l=s.a(f.h(0,p))
if(l==null){B.a.j(c,"\u6ca1\u6709\u6743\u76ca\u300c"+p+"\u300d")
continue}k=q.b
if(!g.b(k)){B.a.j(c,"\u6743\u76ca\u300c"+p+"\u300d\u7684\u9884\u671f\u5fc5\u987b\u662f\u5bf9\u8c61")
continue}for(q=k.gL(),q=q.gv(q),p="\u6743\u76ca\u300c"+p+"\u300d\u7684 ";q.m();){n=q.gq()
m=n.a
j=l.h(0,m)
n=n.b
i=n instanceof A.k
if(i&&j instanceof A.k)h=n.N(0,j)
else if(!J.H(n,j)){i=i&&A.c2(j)&&n.N(0,A.r(A.n(j),A.n(1)))
h=i}else h=!0
if(!h)B.a.j(c,p+m+" \u9884\u671f "+A.l(n)+"\uff0c\u5b9e\u9645 "+A.l(j))}}},
aC:function aC(a,b,c){this.a=a
this.b=b
this.c=c},
h0:function h0(a){this.a=a},
e7:function e7(a,b){this.a=a
this.b=b},
fU:function fU(a){this.a=a},
fV:function fV(a){this.a=a},
fT:function fT(a,b){this.a=a
this.b=b},
fS:function fS(a,b){this.a=a
this.b=b},
at:function at(a,b){this.a=a
this.b=b},
fo:function fo(a){this.a=a},
aH(a){if(a==null)return"\u7a7a\u503c"
if(A.a5(a))return"\u5e03\u5c14\u503c"
if(typeof a=="string")return"\u6587\u672c"
if(a instanceof A.k)return"\u6570\u503c"
if(a instanceof A.ae)return"\u6863\u4f4d\u8868"
if(a instanceof A.aA)return"\u5e74\u7ea7\u8868"
if(a instanceof A.aL)return"\u96c6\u5408"
if(a instanceof A.bJ)return"\u5206\u7ec4\u7ed3\u679c"
return"\u672a\u77e5\u7c7b\u578b"},
mH(a){if(typeof a=="string")return"\u300c"+a+"\u300d"
if(a instanceof A.k)return a.B()
if(A.a5(a))return a?"true":"false"
return A.aH(a)},
eb(a){var t,s,r,q,p,o,n,m,l,k
if(a==null||A.a5(a)||typeof a=="string"||a instanceof A.k)return a
if(a instanceof A.ae){t=A.e([],u.d)
for(s=a.a,r=s.length,q=u.N,p=u.X,o=0;o<s.length;s.length===r||(0,A.i)(s),++o){n=s[o]
m=A.o(q,p)
m.i(0,"from",n.b)
l=n.c
if(l!=null)m.i(0,"to",l)
m.u(0,n.d)
t.push(m)}return t}if(a instanceof A.aA){t=A.o(u.N,u.f)
for(s=a.b,s=new A.a7(s,A.v(s).k("a7<1,2>")).gv(0);s.m();){k=s.d
t.i(0,k.a,k.b)}return t}if(a instanceof A.aL){t=A.e([],u.d)
for(s=a.b,r=s.length,q=u.N,p=u.X,o=0;o<s.length;s.length===r||(0,A.i)(s),++o){m=A.o(q,p)
for(l=s[o].gL().gv(0);l.m();){k=l.gq()
m.i(0,k.a,A.eb(k.b))}t.push(m)}return t}if(a instanceof A.bJ){t=A.o(u.N,u.G)
for(s=a.a,r=s.length,o=0;o<s.length;s.length===r||(0,A.i)(s),++o){k=s[o]
t.i(0,k.a,k.b)}return t}return J.b1(a)},
dV:function dV(a,b,c,d){var _=this
_.a=a
_.b=b
_.c=c
_.d=d},
ae:function ae(a){this.a=a},
aA:function aA(a){this.b=a},
aL:function aL(a){this.b=a},
bJ:function bJ(a){this.a=a},
eR(a){var t,s,r,q=$.iz()
if(!q.b.test(a))throw A.a(A.d("E_SCHEMA","\u7248\u672c\u53f7\u300c"+a+"\u300d\u5fc5\u987b\u662f\u300c\u4e3b.\u6b21.\u4fee\u300d\u4e09\u6bb5\u5f0f\uff0c\u6bcf\u6bb5\u4e3a\u4e0d\u5e26\u524d\u5bfc\u96f6\u7684\u6574\u6570\uff08\u4f8b\u5982 1.0.0\uff09","/version",null))
q=u.bt
t=A.E(new A.R(A.e(a.split("."),u.s),u.e4.a(A.mD()),q),q.k("a0.E"))
q=t.length
if(0>=q)return A.b(t,0)
s=t[0]
if(1>=q)return A.b(t,1)
r=t[1]
if(2>=q)return A.b(t,2)
return new A.ah(s,r,t[2])},
dj(a0){var t,s,r,q,p,o,n,m,l,k,j,i,h="lines",g=new A.h9(),f=new A.h8(g),e=new A.h6(g),d=new A.h7(e),c=u.N,b=u.X,a=A.o(c,b)
for(t=a0.gL(),t=t.gv(t),s=u.W,r=u.d,q=u.f;t.m();){p=t.gq()
o=p.a
if(B.cU.t(0,o))continue
n=p.b
switch(o){case"parameters":p=A.e([],r)
for(s.a(n),m=n.length,l=0;l<n.length;n.length===m||(0,A.i)(n),++l)p.push(f.$1(n[l]))
a.i(0,o,p)
break
case"customFields":p=A.e([],r)
for(s.a(n),m=n.length,l=0;l<n.length;n.length===m||(0,A.i)(n),++l)p.push(g.$2(n[l],B.ae))
a.i(0,o,p)
break
case"session":p=A.o(c,q)
for(m=q.a(n).gL(),m=m.gv(m);m.m();){k=m.gq()
j=k.a
k=q.a(k.b)
p.i(0,j,k.C(h)?A.j(["lines",d.$1(k.h(0,h))],c,s):e.$1(k))}a.i(0,o,p)
break
case"period":q.a(n)
i=A.aT(c,b)
i.u(0,n)
i.i(0,h,d.$1(i.h(0,h)))
a.i(0,o,i)
break
case"monthly":a.i(0,o,d.$1(n))
break
case"obligations":p=A.e([],r)
for(s.a(n),m=n.length,l=0;l<n.length;n.length===m||(0,A.i)(n),++l)p.push(g.$2(n[l],B.cX))
a.i(0,o,p)
break
default:a.i(0,o,n)}}return a},
jG(a,b){var t,s,r,q,p,o,n="/version",m=A.e([],u.J),l=a.w,k=A.eR(l),j=b.w,i=k.ea(A.eR(j)),h=a.d,g=b.d,f=A.aP(A.aR(B.d.a_(A.N(A.dj(h)))))!==A.aP(A.aR(B.d.a_(A.N(A.dj(g))))),e=a.e!==b.e,d=a.f,c=b.f
if(d!==c)B.a.j(m,A.d("E_VERSION_ID","\u65b0\u65e7\u7248\u672c\u7684\u89c4\u5219\u5305 id \u4e0d\u540c\uff08\u300c"+d+"\u300d\u4e0e\u300c"+c+"\u300d\uff09\uff0c\u4e0d\u662f\u540c\u4e00\u4e2a\u89c4\u5219\u5305\u7684\u7248\u672c","/id",null))
else{if(e)d=i==="none"||i==="downgrade"
else d=!1
if(d)B.a.j(m,A.d("E_VERSION_NOT_NEWER",i==="none"?"\u5185\u5bb9\u6709\u53d8\u5316\u4f46\u7248\u672c\u53f7\u4ecd\u662f "+j+"\uff1b\u4fee\u6539\u89c4\u5219\u5305\u5fc5\u987b\u63d0\u9ad8\u7248\u672c\u53f7":"\u65b0\u7248\u672c\u53f7 "+j+" \u4f4e\u4e8e\u5df2\u6709\u7248\u672c "+l+"\uff1b\u7248\u672c\u53f7\u53ea\u80fd\u63d0\u9ad8",n,null))
else if(i==="patch"&&f)B.a.j(m,A.d("E_VERSION_BUMP","\u91d1\u989d\u7b97\u6cd5\u6709\u53d8\u5316\uff08\u8868\u8fbe\u5f0f\u3001\u53c2\u6570\u7c7b\u578b\u6216\u9ed8\u8ba4\u503c\u3001\u671f\u95f4\u6216\u7ed3\u7b97\u65b9\u5f0f\u7b49\uff09\uff0c\u4f46\u7248\u672c\u53f7\u53ea\u5347\u4e86\u4fee\u8ba2\u53f7\uff08"+l+" \u2192 "+j+"\uff09\uff1b\u6539\u91d1\u989d\u7b97\u6cd5\u5fc5\u987b\u5347\u4e3b\u7248\u672c\u6216\u6b21\u7248\u672c\uff08\u4f8b\u5982 "+k.a+"."+(k.b+1)+".0\uff09\uff0c\u53ea\u6539\u6587\u6848\u624d\u5347\u4fee\u8ba2\u53f7",n,null))}h=A.aP(A.aR(B.d.a_(A.N(A.dj(h)))))
g=A.aP(A.aR(B.d.a_(A.N(A.dj(g)))))
d=m.length
t=A.e([],u.d)
for(s=m.length,r=u.N,q=u.X,p=0;p<m.length;m.length===s||(0,A.i)(m),++p){o=m[p]
t.push(A.j(["code",o.a,"message",o.b,"path",o.c,"via",o.d,"aiText",o.gaf()],r,q))}return A.j(["id",c,"previous",l,"next",j,"bump",i,"contentChanged",e,"computationChanged",f,"previousComputationDigest",h,"nextComputationDigest",g,"passed",d===0,"errors",t],r,q)},
ah:function ah(a,b,c){this.a=a
this.b=b
this.c=c},
h9:function h9(){},
h8:function h8(a){this.a=a},
h6:function h6(a){this.a=a},
h7:function h7(a){this.a=a},
n_(){var t,s=new A.hq()
if(typeof s=="function")A.K(A.bo("Attempting to rewrap a JS function."))
t=function(a,b){return function(c){return a(b,c,arguments.length)}}(A.lW,s)
t[$.ir()]=s
v.G.salaryRulesHandleJsonRequest=t},
hq:function hq(){},
jY(a){return v.mangledGlobalNames[a]},
lW(a,b,c){u.Z.a(a)
if(A.c1(c)>=1)return a.$1(b)
return a.$0()},
jJ(a,b,c,d){var t,s,r,q,p,o,n
if(a==null)return B.n
t=typeof a=="string"?[a]:A.X(a,b,"\u8bfe\u6b21\u5217\u8868")
s=[]
for(r=d.x,q=b+"/",p=0;p<t.length;++p){o=t[p]
if(typeof o=="string"){n=A.h(""+p,"~","~0")
B.a.u(s,A.m_(o,q+A.h(n,"/","~1"),c,d,s.length))}else s.push(o)
if(s.length>r)throw A.a(A.d("E_LIMIT_FIXTURE","\u8bfe\u6b21\u6570\u91cf\u8d85\u8fc7\u4e0a\u9650 "+r+" \u6761",b,null))}return s},
m_(a6,a7,a8,a9,b0){var t,s,r,q,p,o,n,m,l,k,j,i,h,g,f,e,d,c,b,a,a0,a1,a2,a3,a4="E_FIXTURE",a5="pricingKey"
if(!B.c.X(a6,"@fixture:"))throw A.a(A.d(a4,"\u8bfe\u6b21\u5217\u8868\u4e2d\u7684\u6587\u672c\u53ea\u80fd\u662f @fixture:<\u540d\u79f0> \u5f15\u7528",a7,null))
t=B.c.V(a6,9)
s=a8.CW.h(0,t)
if(s==null)throw A.a(A.d(a4,"\u89c4\u5219\u5305 fixtures \u4e2d\u6ca1\u6709\u300c"+t+"\u300d",a7,null))
r=A.f("/fixtures",t)
q=u.j.b(s)
p=q?s:[s]
o=[]
for(n=a9.x,m=t+"#",l=u.N,k=u.X,j=t+"-student",i=u.K,h=r+"/",g=0,f=0;f<p.length;++f){if(q){e=A.h(""+f,"~","~0")
d=h+A.h(e,"/","~1")}else d=r
if(!(f<p.length))return A.b(p,f)
c=A.u(p[f],d,"\u5939\u5177")
A.D(c,B.cV,d,"\u5939\u5177")
b=A.an(c,"repeat",d,"\u5939\u5177",n,1)
if(b==null)b=1
e=c.h(0,"lesson")
a=A.h("lesson","~","~0")
a0=A.u(e,d+"/"+A.h(a,"/","~1"),"\u5939\u5177\u8bfe\u6b21")
for(a1=0;a1<b;++a1){++g
a2=m+B.c.ac(B.b.p(g),4,"0")
a3=a0.h(0,"date")
e=A.o(l,k)
e.i(0,"studentId",j)
e.u(0,a0)
e.i(0,"id",a2)
if(!a0.C(a5)){a=a0.h(0,"utc")
if(a==null)a=typeof a3=="string"?a3+"T00:00:00Z":"1970-01-01T00:00:00Z"
e.i(0,a5,A.j(["utc",a,"clock",A.r(A.n(b0+g),A.n(1)),"id",a2],l,i))}o.push(e)
if(b0+o.length>n)throw A.a(A.d("E_LIMIT_FIXTURE","\u5939\u5177\u300c"+t+"\u300d\u751f\u6210\u7684\u8bfe\u6b21\u8d85\u8fc7\u4e0a\u9650 "+n+" \u6761",d,null))}}return o},
h4(a,b,c,d){return A.aP(A.aR(B.d.a_(A.N(A.j(["engine","salary_rules@1.0.0","language",1,"stage",d,"package",b,"params",c,"input",A.aP(A.aR(B.d.a_(A.N(a))))],u.N,u.K)))))},
u(a,b,c){if(u.f.b(a))return a
throw A.a(A.d("E_SCHEMA",c+"\u5fc5\u987b\u662f JSON \u5bf9\u8c61",b,null))},
X(a,b,c){if(u.j.b(a))return a
throw A.a(A.d("E_SCHEMA",c+"\u5fc5\u987b\u662f JSON \u6570\u7ec4",b,null))},
D(a,b,c,d){var t,s
for(t=a.gM(),t=t.gv(t);t.m();){s=t.gq()
if(!b.t(0,s))throw A.a(A.d("E_SCHEMA",d+"\u4e2d\u6709\u4e0d\u8ba4\u8bc6\u7684\u5b57\u6bb5\u300c"+s+"\u300d\uff1b\u5141\u8bb8\u7684\u5b57\u6bb5\uff1a"+b.A(0,"\u3001"),A.f(c,s),null))}},
A(a,b,c,d){var t=a.h(0,b)
if(typeof t=="string"&&t.length!==0)return t
throw A.a(A.d("E_SCHEMA",d+"\u7f3a\u5c11\u6587\u672c\u5b57\u6bb5\u300c"+b+"\u300d",A.f(c,b),null))},
F(a,b,c,d){var t=a.h(0,b)
if(t==null)return null
if(typeof t=="string")return t
throw A.a(A.d("E_SCHEMA",d+"\u7684\u300c"+b+"\u300d\u5fc5\u987b\u662f\u6587\u672c",A.f(c,b),null))},
hs(a,b,c,d){var t=a.h(0,b)
if(t==null)return null
if(A.a5(t))return t
throw A.a(A.d("E_SCHEMA",d+"\u7684\u300c"+b+"\u300d\u5fc5\u987b\u662f true \u6216 false",A.f(c,b),null))},
bA(a,b,c,d){var t=a.h(0,b)
if(t==null)return null
if(t instanceof A.k)return t
if(A.c2(t))return A.r(A.n(t),A.n(1))
throw A.a(A.d("E_SCHEMA",d+"\u7684\u300c"+b+"\u300d\u5fc5\u987b\u662f\u6570\u5b57",A.f(c,b),null))},
an(a,b,c,d,e,f){var t,s,r,q=a.h(0,b)
if(q==null)return null
if(q instanceof A.k)t=q.bY()
else t=A.c2(q)?q:null
s=!0
if(t!=null)if(!(t<f))s=e!=null&&t>e
if(s){s=""+f
r=e==null?"\u4e0d\u5c0f\u4e8e "+s:s+"\uff5e"+A.l(e)
throw A.a(A.d("E_SCHEMA",d+"\u7684\u300c"+b+"\u300d\u5fc5\u987b\u662f"+r+"\u7684\u6574\u6570",A.f(c,b),null))}return t},
jS(a,b,c,d){var t=A.A(a,b,c,d),s=$.ec()
if(!s.b.test(t))throw A.a(A.d("E_SCHEMA",d+"\u7684\u300c"+b+"\u300d\u53ea\u80fd\u7531\u5b57\u6bcd\u5f00\u5934\u3001\u5305\u542b\u5b57\u6bcd\u6570\u5b57\u548c\u4e0b\u5212\u7ebf\uff0c\u6700\u957f 64 \u4e2a\u5b57\u7b26\uff1a\u300c"+t+"\u300d",A.f(c,b),null))
return t},
aR(a9){var t,s,r,q,p,o,n,m,l,k,j,i,h,g,f,e,d,c,b,a,a0,a1,a2,a3,a4,a5,a6=a9.length*8,a7=u.S,a8=A.E(a9,a7)
a8.push(128)
while(B.b.U(a8.length,64)!==56)B.a.j(a8,0)
t=B.b.I(a6,4294967296)
s=a6-t*4294967296
for(r=24;r>=0;r-=8)B.a.j(a8,B.b.c_(t,r)&255)
for(r=24;r>=0;r-=8)B.a.j(a8,B.b.c_(s,r)&255)
q=A.E(B.az,a7)
p=A.hP(64,0,!1,a7)
for(o=0;o<a8.length;o+=64){for(n=0;n<16;++n){m=o+n*4
a7=a8.length
if(!(m<a7))return A.b(a8,m)
l=a8[m]
k=m+1
if(!(k<a7))return A.b(a8,k)
k=a8[k]
j=m+2
if(!(j<a7))return A.b(a8,j)
j=a8[j]
i=m+3
if(!(i<a7))return A.b(a8,i)
B.a.i(p,n,(l<<24|k<<16|j<<8|a8[i])>>>0)}for(n=16;n<64;++n){a7=p[n-15]
l=p[n-2]
B.a.i(p,n,p[n-16]+(((a7>>>7|a7<<25)^(a7>>>18|a7<<14)^a7>>>3)>>>0)+p[n-7]+(((l>>>17|l<<15)^(l>>>19|l<<13)^l>>>10)>>>0)>>>0)}a7=q.length
if(0>=a7)return A.b(q,0)
h=q[0]
if(1>=a7)return A.b(q,1)
g=q[1]
if(2>=a7)return A.b(q,2)
f=q[2]
if(3>=a7)return A.b(q,3)
e=q[3]
if(4>=a7)return A.b(q,4)
d=q[4]
if(5>=a7)return A.b(q,5)
c=q[5]
if(6>=a7)return A.b(q,6)
b=q[6]
if(7>=a7)return A.b(q,7)
a=q[7]
for(a0=h,n=0;n<64;++n,a=b,b=c,c=d,d=a1,e=f,f=g,g=a0,a0=a2){a7=a+(((d>>>6|d<<26)^(d>>>11|d<<21)^(d>>>25|d<<7))>>>0)+((d&c^~d&b)>>>0)+B.av[n]+p[n]>>>0
a1=e+a7>>>0
a2=a7+((((a0>>>2|a0<<30)^(a0>>>13|a0<<19)^(a0>>>22|a0<<10))>>>0)+((a0&g^a0&f^g&f)>>>0)>>>0)>>>0}B.a.i(q,0,h+a0>>>0)
if(1>=q.length)return A.b(q,1)
B.a.i(q,1,q[1]+g>>>0)
if(2>=q.length)return A.b(q,2)
B.a.i(q,2,q[2]+f>>>0)
if(3>=q.length)return A.b(q,3)
B.a.i(q,3,q[3]+e>>>0)
if(4>=q.length)return A.b(q,4)
B.a.i(q,4,q[4]+d>>>0)
if(5>=q.length)return A.b(q,5)
B.a.i(q,5,q[5]+c>>>0)
if(6>=q.length)return A.b(q,6)
B.a.i(q,6,q[6]+b>>>0)
if(7>=q.length)return A.b(q,7)
B.a.i(q,7,q[7]+a>>>0)}a3=A.e([],u.Y)
for(a7=q.length,a4=0;a4<q.length;q.length===a7||(0,A.i)(q),++a4){a5=q[a4]
B.a.j(a3,a5>>>24&255)
B.a.j(a3,a5>>>16&255)
B.a.j(a3,a5>>>8&255)
B.a.j(a3,a5&255)}return a3},
aP(a){var t,s,r
for(t=a.length,s=0,r="";s<a.length;a.length===t||(0,A.i)(a),++s)r+=B.c.ac(B.b.cR(a[s],16),2,"0")
return r.charCodeAt(0)==0?r:r},
jV(a,b){var t,s,r,q="/input",p="\u8bd5\u7b97\u8bf7\u6c42",o="stage",n=A.u(b,q,p)
A.D(n,B.da,q,p)
t=A.A(n,o,q,p)
s=n.h(0,"input")
switch(t){case"session":return A.j(["stage",t,"result",a.aE(s)],u.N,u.X)
case"sessions":return A.j(["stage",t,"result",a.av(s)],u.N,u.X)
case"period":return A.j(["stage",t,"result",a.aR(s)],u.N,u.X)
case"periodFor":return A.j(["stage",t,"result",a.bj(s)],u.N,u.X)
case"obligations":return A.j(["stage",t,"result",a.aL(s)],u.N,u.X)
case"month":r=A.o(u.N,u.X)
r.i(0,o,t)
r.u(0,A.ea(a,s))
return r}throw A.a(A.d("E_REQUEST","\u8bd5\u7b97\u9636\u6bb5\u300c"+t+"\u300d\u4e0d\u652f\u6301\uff1b\u53ef\u9009\uff1a"+B.dm.A(0,"\u3001"),A.f(q,o),null))},
ea(c7,c8){var t,s,r,q,p,o,n,m,l,k,j,i,h,g,f,e,d,c,b,a,a0,a1,a2,a3,a4,a5,a6,a7,a8,a9,b0,b1,b2,b3,b4="/input/input",b5="\u6708\u5ea6\u8bd5\u7b97\u8f93\u5165",b6="lessons",b7=null,b8="students",b9="grades",c0="institution",c1="lessonId",c2="id",c3="period",c4="timezone",c5="date",c6=A.u(c8,b4,b5)
A.D(c6,B.dp,b4,b5)
t=c7.a
s=c6.h(0,b6)==null?B.n:A.X(c6.h(0,b6),A.f(b4,b6),"\u8bfe\u6b21\u5217\u8868")
r=u.N
q=u.f
p=A.o(r,q)
o=t.as
if(o.gaK(o)){o=A.o(r,u.X)
o.i(0,b6,s)
if(c6.h(0,b8)!=null)o.i(0,b8,c6.h(0,b8))
if(c6.h(0,b9)!=null)o.i(0,b9,c6.h(0,b9))
if(c6.h(0,c0)!=null)o.i(0,c0,c6.h(0,c0))
n=c7.av(o)
for(o=u.W.a(n.h(0,b6)),m=o.length,l=0;l<o.length;o.length===m||(0,A.i)(o),++l){k=q.a(o[l])
p.i(0,A.w(k.h(0,c1)),q.a(k.h(0,"amounts")))}}else n=b7
j=A.o(r,u.h)
if(t.ax!=null){o=A.e([],u.d)
for(m=s.length,i=u.X,h=u.V,l=0;l<s.length;s.length===m||(0,A.i)(s),++l){c8=s[l]
if(q.b(c8)&&!J.H(c8.h(0,"price"),!1)){g=A.aT(r,i)
g.u(0,c8)
f=A.o(r,h)
e=p.h(0,c8.h(0,c2))
e=(e==null?B.e:e).gL()
e=e.gv(e)
while(e.m()){d=e.gq()
f.i(0,d.a,A.aW(A.w(d.b)))}g.i(0,"lines",f)
o.push(g)}}m=A.o(r,i)
for(i=c6.gL(),i=i.gv(i);i.m();){h=i.gq()
g=h.a
if(g!=="lessons")m.i(0,g,h.b)}m.i(0,t.y==="group"?"groupLessons":b6,o)
c=c7.aR(m)
m=A.a_(r)
for(i=u.W,h=i.a(c.h(0,"excludedLessonIds")),g=h.length,l=0;l<h.length;h.length===g||(0,A.i)(h),++l)m.j(0,A.w(h[l]))
h=A.a_(r)
for(g=o.length,l=0;l<o.length;o.length===g||(0,A.i)(o),++l){b=o[l]
if(!m.t(0,b.h(0,c2)))h.j(0,A.w(b.h(0,c2)))}for(o=i.a(c.h(0,"replaced")),m=o.length,g=u.s,l=0;l<o.length;o.length===m||(0,A.i)(o),++l){a=q.a(o[l])
f=A.w(a.h(0,c1))
e=A.e([],g)
for(d=i.a(a.h(0,"lineIds")),a0=d.length,a1=0;a1<d.length;d.length===a0||(0,A.i)(d),++a1)e.push(A.w(d[a1]))
j.i(0,f,e)}a2=h}else{if(t.ay!=null&&c6.h(0,c3)!=null){o=A.bK(A.u(c6.h(0,c3),A.f(b4,c3),"\u671f\u95f4"),r,u.X)
o.i(0,c4,A.A(c6,c4,b4,b5))
a3=c7.bj(o)
a4=A.w(a3.h(0,"start"))
a5=A.w(a3.h(0,"end"))
o=A.a_(r)
for(m=s.length,l=0;l<s.length;s.length===m||(0,A.i)(s),++l){b=s[l]
i=!1
if(q.b(b))if(typeof b.h(0,c5)=="string"){h=A.w(b.h(0,c5))
if(h===a4)h=0
else h=h<a4?-1:1
if(h>=0){i=A.w(b.h(0,c5))
if(i===a5)i=0
else i=i<a5?-1:1
i=i<0}}if(i)o.j(0,A.w(b.h(0,c2)))}a2=o}else a2=b7
c=b7}a6=$.G()
q=p.$ti.k("O<1>")
a7=A.E(new A.O(p,q),q.k("p.E"))
B.a.W(a7)
for(q=a7.length,a8=a6,a9=0,l=0;l<a7.length;a7.length===q||(0,A.i)(a7),++l){b0=a7[l]
if(a2!=null&&!a2.t(0,b0))continue;++a9
for(o=p.h(0,b0).gL(),o=o.gv(o);o.m();){m=o.gq()
b1=A.aW(A.w(m.b))
i=b1.b
h=a6.a.l(0,i)
g=b1.a
f=a6.b
a6=A.r(h.H(0,g.l(0,f)),f.l(0,i))
h=j.h(0,b0)
m=h==null?b7:B.a.t(h,m.a)
if(m===!0){m=a8.b
a8=A.r(a8.a.l(0,i).H(0,g.l(0,m)),m.l(0,i))}}}if(c==null)b2=$.G()
else{q=A.aW(A.w(c.h(0,"total")))
q.toString
b2=q}b3=a6.a2(0,a8).H(0,b2)
return A.j(["sessions",n,"period",c,"summary",A.j(["lessonCount",a9,"perLessonTotal",a6.ai(2),"replacedTotal",a8.ai(2),"periodTotal",b2.ai(2),"total",b3.ai(2),"totalFen",b3.cQ().aN(0)],r,u.K)],r,u.X)}},B={}
var w=[A,J,B]
var $={}
A.hL.prototype={}
J.dz.prototype={
N(a,b){return a===b},
gS(a){return A.cV(a)},
p(a){return"Instance of '"+A.dM(a)+"'"},
ga1(a){return A.aZ(A.ia(this))}}
J.dB.prototype={
p(a){return String(a)},
gS(a){return a?519018:218159},
ga1(a){return A.aZ(u.y)},
$iaf:1,
$iz:1}
J.cG.prototype={
N(a,b){return null==b},
p(a){return"null"},
gS(a){return 0},
$iaf:1,
$ib9:1}
J.cI.prototype={$iao:1}
J.br.prototype={
gS(a){return 0},
ga1(a){return B.dZ},
p(a){return String(a)}}
J.dL.prototype={}
J.bT.prototype={}
J.b4.prototype={
p(a){var t=a[$.k_()]
if(t==null)t=a[$.ir()]
if(t==null)return this.cZ(a)
return"JavaScript function for "+J.b1(t)},
$ibF:1}
J.ci.prototype={
gS(a){return 0},
p(a){return String(a)}}
J.cj.prototype={
gS(a){return 0},
p(a){return String(a)}}
J.y.prototype={
j(a,b){A.J(a).c.a(b)
a.$flags&1&&A.U(a,29)
a.push(b)},
u(a,b){var t
A.J(a).k("p<1>").a(b)
a.$flags&1&&A.U(a,"addAll",2)
if(Array.isArray(b)){this.d0(a,b)
return}for(t=J.bB(b);t.m();)a.push(t.gq())},
d0(a,b){var t,s
u.o.a(b)
t=b.length
if(t===0)return
if(a===b)throw A.a(A.aj(a))
for(s=0;s<t;++s)a.push(b[s])},
A(a,b){var t,s=A.hP(a.length,"",!1,u.N)
for(t=0;t<a.length;++t)this.i(s,t,A.l(a[t]))
return s.join(b)},
O(a,b,c,d){var t,s,r
d.a(b)
A.J(a).ad(d).k("1(1,2)").a(c)
t=a.length
for(s=b,r=0;r<t;++r){s=c.$2(s,a[r])
if(a.length!==t)throw A.a(A.aj(a))}return s},
a4(a,b){if(!(b>=0&&b<a.length))return A.b(a,b)
return a[b]},
cY(a,b){var t
if(b<0||b>a.length)throw A.a(A.av(b,0,a.length,"start",null))
t=a.length
if(b===t)return A.e([],A.J(a))
return A.e(a.slice(b,t),A.J(a))},
gap(a){if(a.length>0)return a[0]
throw A.a(A.bH())},
gbd(a){var t=a.length
if(t>0)return a[t-1]
throw A.a(A.bH())},
gaz(a){var t=a.length
if(t===1){if(0>=t)return A.b(a,0)
return a[0]}if(t===0)throw A.a(A.bH())
throw A.a(A.hJ())},
aa(a,b){var t,s
A.J(a).k("z(1)").a(b)
t=a.length
for(s=0;s<t;++s){if(b.$1(a[s]))return!0
if(a.length!==t)throw A.a(A.aj(a))}return!1},
eg(a,b){var t,s
A.J(a).k("z(1)").a(b)
t=a.length
for(s=0;s<t;++s){if(!b.$1(a[s]))return!1
if(a.length!==t)throw A.a(A.aj(a))}return!0},
a6(a,b){var t,s,r,q,p,o=A.J(a)
o.k("q(1,1)?").a(b)
a.$flags&2&&A.U(a,"sort")
t=a.length
if(t<2)return
if(b==null)b=J.m9()
if(t===2){s=a[0]
r=a[1]
o=b.$2(s,r)
if(typeof o!=="number")return o.cW()
if(o>0){a[0]=r
a[1]=s}return}q=0
if(o.c.b(null))for(p=0;p<a.length;++p)if(a[p]===void 0){a[p]=null;++q}a.sort(A.mA(b,2))
if(q>0)this.dR(a,q)},
W(a){return this.a6(a,null)},
dR(a,b){var t,s=a.length
for(;t=s-1,s>0;s=t)if(a[t]===null){a[t]=void 0;--b
if(b===0)break}},
aJ(a,b){var t,s=a.length
if(0>=s)return-1
for(t=0;t<s;++t){if(!(t<a.length))return A.b(a,t)
if(J.H(a[t],b))return t}return-1},
t(a,b){var t
for(t=0;t<a.length;++t)if(J.H(a[t],b))return!0
return!1},
ga0(a){return a.length===0},
gaK(a){return a.length!==0},
p(a){return A.hK(a,"[","]")},
gv(a){return new J.cB(a,a.length,A.J(a).k("cB<1>"))},
gS(a){return A.cV(a)},
gD(a){return a.length},
i(a,b,c){A.J(a).c.a(c)
a.$flags&2&&A.U(a)
if(!(b>=0&&b<a.length))throw A.a(A.jH(a,b))
a[b]=c},
cU(a,b){return new A.bW(a,b.k("bW<0>"))},
ga1(a){return A.aZ(A.J(a))},
$iL:1,
$ip:1,
$iQ:1}
J.dA.prototype={
eq(a){var t,s,r
if(!Array.isArray(a))return null
t=a.$flags|0
if((t&4)!==0)s="const, "
else if((t&2)!==0)s="unmodifiable, "
else s=(t&1)!==0?"fixed, ":""
r="Instance of '"+A.dM(a)+"'"
if(s==="")return r
return r+" ("+s+"length: "+a.length+")"}}
J.ez.prototype={}
J.cB.prototype={
gq(){var t=this.d
return t==null?this.$ti.c.a(t):t},
m(){var t,s=this,r=s.a,q=r.length
if(s.b!==q){r=A.i(r)
throw A.a(r)}t=s.c
if(t>=q){s.d=null
return!1}s.d=r[t]
s.c=t+1
return!0},
$iW:1}
J.ch.prototype={
n(a,b){var t
A.jq(b)
if(a<b)return-1
else if(a>b)return 1
else if(a===b){if(a===0){t=this.gbc(b)
if(this.gbc(a)===t)return 0
if(this.gbc(a))return-1
return 1}return 0}else if(isNaN(a)){if(isNaN(b))return 0
return 1}else return-1},
gbc(a){return a===0?1/a<0:a<0},
aN(a){var t
if(a>=-2147483648&&a<=2147483647)return a|0
if(isFinite(a)){t=a<0?Math.ceil(a):Math.floor(a)
return t+0}throw A.a(A.d4(""+a+".toInt()"))},
eb(a){var t,s
if(a>=0){if(a<=2147483647){t=a|0
return a===t?t:t+1}}else if(a>=-2147483648)return a|0
s=Math.ceil(a)
if(isFinite(s))return s
throw A.a(A.d4(""+a+".ceil()"))},
cS(a,b){var t
if(b>20)throw A.a(A.av(b,0,20,"fractionDigits",null))
t=a.toFixed(b)
if(a===0&&this.gbc(a))return"-"+t
return t},
cR(a,b){var t,s,r,q,p
if(b<2||b>36)throw A.a(A.av(b,2,36,"radix",null))
t=a.toString(b)
s=t.length
r=s-1
if(!(r>=0))return A.b(t,r)
if(t.charCodeAt(r)!==41)return t
q=/^([\da-z]+)(?:\.([\da-z]+))?\(e\+(\d+)\)$/.exec(t)
if(q==null)A.K(A.d4("Unexpected toString result: "+t))
s=q.length
if(1>=s)return A.b(q,1)
t=q[1]
if(3>=s)return A.b(q,3)
p=+q[3]
s=q[2]
if(s!=null){t+=s
p-=s.length}return t+B.c.l("0",p)},
p(a){if(a===0&&1/a<0)return"-0.0"
else return""+a},
gS(a){var t,s,r,q,p=a|0
if(a===p)return p&536870911
t=Math.abs(a)
s=Math.log(t)/0.6931471805599453|0
r=Math.pow(2,s)
q=t<1?t/r:r/t
return((q*9007199254740992|0)+(q*3542243181176521|0))*599197+s*1259&536870911},
U(a,b){var t=a%b
if(t===0)return 0
if(t>0)return t
if(b<0)return t-b
else return t+b},
al(a,b){if((a|0)===a)if(b>=1)return a/b|0
return this.cv(a,b)},
I(a,b){return(a|0)===a?a/b|0:this.cv(a,b)},
cv(a,b){var t=a/b
if(t>=-2147483648&&t<=2147483647)return t|0
if(t>0){if(t!==1/0)return Math.floor(t)}else if(t>-1/0)return Math.ceil(t)
throw A.a(A.d4("Result of truncating division is "+A.l(t)+": "+A.l(a)+" ~/ "+b))},
aw(a,b){if(b<0)throw A.a(A.id(b))
return b>31?0:a<<b>>>0},
aG(a,b){var t
if(a>0)t=this.cu(a,b)
else{t=b>31?31:b
t=a>>t>>>0}return t},
bK(a,b){if(0>b)throw A.a(A.id(b))
return this.cu(a,b)},
cu(a,b){return b>31?0:a>>>b},
c_(a,b){if(b<0)throw A.a(A.id(b))
return this.dY(a,b)},
dY(a,b){if(b>31)return 0
return a>>>b},
ga1(a){return A.aZ(u.p)},
$ia3:1,
$iaG:1}
J.cF.prototype={
gan(a){var t,s=a<0?-a-1:a,r=s
for(t=32;r>=4294967296;){r=this.I(r,4294967296)
t+=32}return t-Math.clz32(r)},
ga1(a){return A.aZ(u.S)},
$iaf:1,
$iq:1}
J.dC.prototype={
ga1(a){return A.aZ(u.i)},
$iaf:1}
J.bq.prototype={
b5(a,b,c){var t=b.length
if(c>t)throw A.a(A.av(c,0,t,null,null))
return new A.e4(b,a,c)},
b4(a,b){return this.b5(a,b,0)},
bP(a,b){var t=b.length,s=a.length
if(t>s)return!1
return b===this.V(a,s-t)},
cO(a,b,c){return A.n8(a,b,c,0)},
aF(a,b,c){var t
if(c<0||c>a.length)throw A.a(A.av(c,0,a.length,null,null))
t=c+b.length
if(t>a.length)return!1
return b===a.substring(c,t)},
X(a,b){return this.aF(a,b,0)},
a8(a,b,c){return a.substring(b,A.hT(b,c,a.length))},
V(a,b){return this.a8(a,b,null)},
bp(a){var t,s,r,q=a.trim(),p=q.length
if(p===0)return q
if(0>=p)return A.b(q,0)
if(q.charCodeAt(0)===133){t=J.l_(q,1)
if(t===p)return""}else t=0
s=p-1
if(!(s>=0))return A.b(q,s)
r=q.charCodeAt(s)===133?J.iN(q,s):p
if(t===0&&r===p)return q
return q.substring(t,r)},
cT(a){var t,s=a.trimEnd(),r=s.length
if(r===0)return s
t=r-1
if(!(t>=0))return A.b(s,t)
if(s.charCodeAt(t)!==133)return s
return s.substring(0,J.iN(s,t))},
l(a,b){var t,s
if(0>=b)return""
if(b===1||a.length===0)return a
if(b!==b>>>0)throw A.a(B.aq)
for(t=a,s="";;){if((b&1)===1)s=t+s
b=b>>>1
if(b===0)break
t+=t}return s},
ac(a,b,c){var t=b-a.length
if(t<=0)return a
return this.l(c,t)+a},
em(a,b,c){var t=b-a.length
if(t<=0)return a
return a+this.l(c,t)},
aJ(a,b){var t=a.indexOf(b,0)
return t},
t(a,b){return A.n3(a,b,0)},
n(a,b){var t
A.w(b)
if(a===b)t=0
else t=a<b?-1:1
return t},
p(a){return a},
gS(a){var t,s,r
for(t=a.length,s=0,r=0;r<t;++r){s=s+a.charCodeAt(r)&536870911
s=s+((s&524287)<<10)&536870911
s^=s>>6}s=s+((s&67108863)<<3)&536870911
s^=s>>11
return s+((s&16383)<<15)&536870911},
ga1(a){return A.aZ(u.N)},
gD(a){return a.length},
$iaf:1,
$ia3:1,
$ieS:1,
$ic:1}
A.cK.prototype={
p(a){return"LateInitializationError: "+this.a}}
A.f8.prototype={}
A.L.prototype={}
A.a0.prototype={
gv(a){var t=this
return new A.au(t,t.gD(t),A.v(t).k("au<a0.E>"))},
A(a,b){var t,s,r,q=this,p=q.gD(q)
if(b.length!==0){if(p===0)return""
t=A.l(q.a4(0,0))
if(p!==q.gD(q))throw A.a(A.aj(q))
for(s=t,r=1;r<p;++r){s=s+b+A.l(q.a4(0,r))
if(p!==q.gD(q))throw A.a(A.aj(q))}return s.charCodeAt(0)==0?s:s}else{for(r=0,s="";r<p;++r){s+=A.l(q.a4(0,r))
if(p!==q.gD(q))throw A.a(A.aj(q))}return s.charCodeAt(0)==0?s:s}},
ek(a){return this.A(0,"")},
bX(a,b){var t,s,r,q=this
A.v(q).k("a0.E(a0.E,a0.E)").a(b)
t=q.gD(q)
if(t===0)throw A.a(A.bH())
s=q.a4(0,0)
for(r=1;r<t;++r){s=b.$2(s,q.a4(0,r))
if(t!==q.gD(q))throw A.a(A.aj(q))}return s}}
A.d0.prototype={
gdi(){var t=this.a.length,s=this.c
if(s==null||s>t)return t
return s},
gdZ(){var t=this.a.length,s=this.b
if(s>t)return t
return s},
gD(a){var t,s=this.a.length,r=this.b
if(r>=s)return 0
t=this.c
if(t==null||t>=s)return s-r
return t-r},
a4(a,b){var t=this,s=t.gdZ()+b,r=t.gdi()
if(s>=r)throw A.a(A.hI(b,t.gD(0),t,"index"))
return J.hG(t.a,s)},
bn(a){var t,s,r,q,p=this,o=p.b,n=p.a,m=n.length,l=p.c
if(l!=null&&l<m)m=l
t=m-o
if(t<=0){n=J.iL(0,p.$ti.c)
return n}s=J.bm(n)
r=A.hP(t,s.a4(n,o),!0,p.$ti.c)
for(q=1;q<t;++q){B.a.i(r,q,s.a4(n,o+q))
if(n.length<m)throw A.a(A.aj(p))}return r}}
A.au.prototype={
gq(){var t=this.d
return t==null?this.$ti.c.a(t):t},
m(){var t,s=this,r=s.a,q=J.cy(r),p=q.gD(r)
if(s.b!==p)throw A.a(A.aj(r))
t=s.c
if(t>=p){s.d=null
return!1}s.d=q.a4(r,t);++s.c
return!0},
$iW:1}
A.bL.prototype={
gv(a){var t=this.a
return new A.cO(t.gv(t),this.b,A.v(this).k("cO<1,2>"))},
gD(a){var t=this.a
return t.gD(t)}}
A.bE.prototype={$iL:1}
A.cO.prototype={
m(){var t=this,s=t.b
if(s.m()){t.a=t.c.$1(s.gq())
return!0}t.a=null
return!1},
gq(){var t=this.a
return t==null?this.$ti.y[1].a(t):t},
$iW:1}
A.R.prototype={
gD(a){return J.c8(this.a)},
a4(a,b){return this.b.$1(J.hG(this.a,b))}}
A.V.prototype={
gv(a){return new A.bV(J.bB(this.a),this.b,this.$ti.k("bV<1>"))}}
A.bV.prototype={
m(){var t,s
for(t=this.a,s=this.b;t.m();)if(s.$1(t.gq()))return!0
return!1},
gq(){return this.a.gq()},
$iW:1}
A.bW.prototype={
gv(a){return new A.d5(J.bB(this.a),this.$ti.k("d5<1>"))}}
A.d5.prototype={
m(){var t,s
for(t=this.a,s=this.$ti.c;t.m();)if(s.b(t.gq()))return!0
return!1},
gq(){return this.$ti.c.a(this.a.gq())},
$iW:1}
A.ce.prototype={}
A.bP.prototype={
gD(a){return this.a.length},
a4(a,b){var t=this.a
return J.hG(t,t.length-1-b)}}
A.aa.prototype={$r:"+(1,2)",$s:1}
A.cu.prototype={$r:"+branch,lines(1,2)",$s:2}
A.c0.prototype={$r:"+firstFrom,value(1,2)",$s:3}
A.bx.prototype={$r:"+customRate,name,version(1,2,3)",$s:4}
A.db.prototype={$r:"+key,price,quantity(1,2,3)",$s:5}
A.cC.prototype={
ga0(a){return this.gD(this)===0},
gaK(a){return this.gD(this)!==0},
p(a){return A.hQ(this)},
i(a,b,c){var t=A.v(this)
t.c.a(b)
t.y[1].a(c)
A.kN()},
gL(){return new A.bk(this.ef(),A.v(this).k("bk<M<1,2>>"))},
ef(){var t=this
return function(){var s=0,r=1,q=[],p,o,n,m,l
return function $async$gL(a,b,c){if(b===1){q.push(c)
s=r}for(;;)switch(s){case 0:p=t.gM(),p=p.gv(p),o=A.v(t),n=o.y[1],o=o.k("M<1,2>")
case 2:if(!p.m()){s=3
break}m=p.gq()
l=t.h(0,m)
s=4
return a.b=new A.M(m,l==null?n.a(l):l,o),1
case 4:s=2
break
case 3:return 0
case 1:return a.c=q.at(-1),3}}}},
$ix:1}
A.C.prototype={
gD(a){return this.b.length},
gcf(){var t=this.$keys
if(t==null){t=Object.keys(this.a)
this.$keys=t}return t},
C(a){if(typeof a!="string")return!1
if("__proto__"===a)return!1
return this.a.hasOwnProperty(a)},
h(a,b){if(!this.C(b))return null
return this.b[this.a[b]]},
b9(a,b){var t,s,r,q
this.$ti.k("~(1,2)").a(b)
t=this.gcf()
s=this.b
for(r=t.length,q=0;q<r;++q)b.$2(t[q],s[q])},
gM(){return new A.bX(this.gcf(),this.$ti.k("bX<1>"))},
gaq(){return new A.bX(this.b,this.$ti.k("bX<2>"))}}
A.bX.prototype={
gD(a){return this.a.length},
gv(a){var t=this.a
return new A.bi(t,t.length,this.$ti.k("bi<1>"))}}
A.bi.prototype={
gq(){var t=this.d
return t==null?this.$ti.c.a(t):t},
m(){var t=this,s=t.c
if(s>=t.b){t.d=null
return!1}t.d=t.a[s]
t.c=s+1
return!0},
$iW:1}
A.cc.prototype={
j(a,b){A.v(this).c.a(b)
A.kO()}}
A.m.prototype={
gD(a){return this.b},
ga0(a){return this.b===0},
gv(a){var t,s=this,r=s.$keys
if(r==null){r=Object.keys(s.a)
s.$keys=r}t=r
return new A.bi(t,t.length,s.$ti.k("bi<1>"))},
t(a,b){if(typeof b!="string")return!1
if("__proto__"===b)return!1
return this.a.hasOwnProperty(b)}}
A.cf.prototype={
gD(a){return this.a.length},
ga0(a){return this.a.length===0},
gv(a){var t=this.a
return new A.bi(t,t.length,this.$ti.k("bi<1>"))},
dq(){var t,s,r,q,p=this,o=p.$map
if(o==null){o=new A.cJ(p.$ti.k("cJ<1,1>"))
for(t=p.a,s=t.length,r=0;r<t.length;t.length===s||(0,A.i)(t),++r){q=t[r]
o.i(0,q,q)}p.$map=o}return o},
t(a,b){return this.dq().C(b)}}
A.cY.prototype={}
A.fa.prototype={
ag(a){var t,s,r=this,q=new RegExp(r.a).exec(a)
if(q==null)return null
t=Object.create(null)
s=r.b
if(s!==-1)t.arguments=q[s+1]
s=r.c
if(s!==-1)t.argumentsExpr=q[s+1]
s=r.d
if(s!==-1)t.expr=q[s+1]
s=r.e
if(s!==-1)t.method=q[s+1]
s=r.f
if(s!==-1)t.receiver=q[s+1]
return t}}
A.cT.prototype={
p(a){return"Null check operator used on a null value"}}
A.dD.prototype={
p(a){var t,s=this,r="NoSuchMethodError: method not found: '",q=s.b
if(q==null)return"NoSuchMethodError: "+s.a
t=s.c
if(t==null)return r+q+"' ("+s.a+")"
return r+q+"' on '"+t+"' ("+s.a+")"}}
A.dX.prototype={
p(a){var t=this.a
return t.length===0?"Error":"Error: "+t}}
A.eH.prototype={
p(a){return"Throw of null ('"+(this.a===null?"null":"undefined")+"' from JavaScript)"}}
A.bp.prototype={
p(a){var t=this.constructor,s=t==null?null:t.name
return"Closure '"+A.jZ(s==null?"unknown":s)+"'"},
ga1(a){var t=A.ig(this)
return A.aZ(t==null?A.c4(this):t)},
$ibF:1,
ger(){return this},
$C:"$1",
$R:1,
$D:null}
A.dp.prototype={$C:"$0",$R:0}
A.dq.prototype={$C:"$2",$R:2}
A.dU.prototype={}
A.dS.prototype={
p(a){var t=this.$static_name
if(t==null)return"Closure of unknown static method"
return"Closure '"+A.jZ(t)+"'"}}
A.c9.prototype={
N(a,b){if(b==null)return!1
if(this===b)return!0
if(!(b instanceof A.c9))return!1
return this.$_target===b.$_target&&this.a===b.a},
gS(a){return(A.im(this.a)^A.cV(this.$_target))>>>0},
p(a){return"Closure '"+this.$_name+"' of "+("Instance of '"+A.dM(this.a)+"'")}}
A.dQ.prototype={
p(a){return"RuntimeError: "+this.a}}
A.aJ.prototype={
gD(a){return this.a},
ga0(a){return this.a===0},
gaK(a){return this.a!==0},
gM(){return new A.O(this,A.v(this).k("O<1>"))},
gaq(){return new A.ad(this,A.v(this).k("ad<2>"))},
gL(){return new A.a7(this,A.v(this).k("a7<1,2>"))},
C(a){var t,s
if(typeof a=="string"){t=this.b
if(t==null)return!1
return t[a]!=null}else if(typeof a=="number"&&(a&0x3fffffff)===a){s=this.c
if(s==null)return!1
return s[a]!=null}else return this.eh(a)},
eh(a){var t=this.d
if(t==null)return!1
return this.bb(this.cd(t,a),a)>=0},
u(a,b){A.v(this).k("x<1,2>").a(b).b9(0,new A.eA(this))},
h(a,b){var t,s,r,q,p=null
if(typeof b=="string"){t=this.b
if(t==null)return p
s=t[b]
r=s==null?p:s.b
return r}else if(typeof b=="number"&&(b&0x3fffffff)===b){q=this.c
if(q==null)return p
s=q[b]
r=s==null?p:s.b
return r}else return this.ei(b)},
ei(a){var t,s,r=this.d
if(r==null)return null
t=this.cd(r,a)
s=this.bb(t,a)
if(s<0)return null
return t[s].b},
i(a,b,c){var t,s,r=this,q=A.v(r)
q.c.a(b)
q.y[1].a(c)
if(typeof b=="string"){t=r.b
r.c0(t==null?r.b=r.bF():t,b,c)}else if(typeof b=="number"&&(b&0x3fffffff)===b){s=r.c
r.c0(s==null?r.c=r.bF():s,b,c)}else r.ej(b,c)},
ej(a,b){var t,s,r,q,p=this,o=A.v(p)
o.c.a(a)
o.y[1].a(b)
t=p.d
if(t==null)t=p.d=p.bF()
s=p.bT(a)
r=t[s]
if(r==null)t[s]=[p.bG(a,b)]
else{q=p.bb(r,a)
if(q>=0)r[q].b=b
else r.push(p.bG(a,b))}},
cN(a,b){var t=this.dP(this.b,b)
return t},
b9(a,b){var t,s,r=this
A.v(r).k("~(1,2)").a(b)
t=r.e
s=r.r
while(t!=null){b.$2(t.a,t.b)
if(s!==r.r)throw A.a(A.aj(r))
t=t.c}},
c0(a,b,c){var t,s=A.v(this)
s.c.a(b)
s.y[1].a(c)
t=a[b]
if(t==null)a[b]=this.bG(b,c)
else t.b=c},
dP(a,b){var t
if(a==null)return null
t=a[b]
if(t==null)return null
this.e4(t)
delete a[b]
return t.b},
ck(){this.r=this.r+1&1073741823},
bG(a,b){var t=this,s=A.v(t),r=new A.eC(s.c.a(a),s.y[1].a(b))
if(t.e==null)t.e=t.f=r
else{s=t.f
s.toString
r.d=s
t.f=s.c=r}++t.a
t.ck()
return r},
e4(a){var t=this,s=a.d,r=a.c
if(s==null)t.e=r
else s.c=r
if(r==null)t.f=s
else r.d=s;--t.a
t.ck()},
bT(a){return J.az(a)&1073741823},
cd(a,b){return a[this.bT(b)]},
bb(a,b){var t,s
if(a==null)return-1
t=a.length
for(s=0;s<t;++s)if(J.H(a[s].a,b))return s
return-1},
p(a){return A.hQ(this)},
bF(){var t=Object.create(null)
t["<non-identifier-key>"]=t
delete t["<non-identifier-key>"]
return t},
$ihN:1}
A.eA.prototype={
$2(a,b){var t=this.a,s=A.v(t)
t.i(0,s.c.a(a),s.y[1].a(b))},
$S(){return A.v(this.a).k("~(1,2)")}}
A.eC.prototype={}
A.O.prototype={
gD(a){return this.a.a},
gv(a){var t=this.a
return new A.b6(t,t.r,t.e,this.$ti.k("b6<1>"))}}
A.b6.prototype={
gq(){return this.d},
m(){var t,s=this,r=s.a
if(s.b!==r.r)throw A.a(A.aj(r))
t=s.c
if(t==null){s.d=null
return!1}else{s.d=t.a
s.c=t.c
return!0}},
$iW:1}
A.ad.prototype={
gD(a){return this.a.a},
gv(a){var t=this.a
return new A.P(t,t.r,t.e,this.$ti.k("P<1>"))}}
A.P.prototype={
gq(){return this.d},
m(){var t,s=this,r=s.a
if(s.b!==r.r)throw A.a(A.aj(r))
t=s.c
if(t==null){s.d=null
return!1}else{s.d=t.b
s.c=t.c
return!0}},
$iW:1}
A.a7.prototype={
gD(a){return this.a.a},
gv(a){var t=this.a
return new A.b5(t,t.r,t.e,this.$ti.k("b5<1,2>"))}}
A.b5.prototype={
gq(){var t=this.d
t.toString
return t},
m(){var t,s=this,r=s.a
if(s.b!==r.r)throw A.a(A.aj(r))
t=s.c
if(t==null){s.d=null
return!1}else{s.d=new A.M(t.a,t.b,s.$ti.k("M<1,2>"))
s.c=t.c
return!0}},
$iW:1}
A.cJ.prototype={
bT(a){return A.mz(a)&1073741823},
bb(a,b){var t,s
if(a==null)return-1
t=a.length
for(s=0;s<t;++s)if(J.H(a[s].a,b))return s
return-1}}
A.hm.prototype={
$1(a){return this.a(a)},
$S:52}
A.hn.prototype={
$2(a,b){return this.a(a,b)},
$S:60}
A.ho.prototype={
$1(a){return this.a(A.w(a))},
$S:16}
A.aw.prototype={
ga1(a){return A.aZ(this.ce())},
ce(){return A.mJ(this.$r,this.bB())},
p(a){return this.cw(!1)},
cw(a){var t,s,r,q,p,o=this.dk(),n=this.bB(),m=(a?"Record ":"")+"("
for(t=o.length,s="",r=0;r<t;++r,s=", "){m+=s
q=o[r]
if(typeof q=="string")m=m+q+": "
if(!(r<n.length))return A.b(n,r)
p=n[r]
m=a?m+A.iW(p):m+A.l(p)}m+=")"
return m.charCodeAt(0)==0?m:m},
dk(){var t,s=this.$s
while($.fr.length<=s)B.a.j($.fr,null)
t=$.fr[s]
if(t==null){t=this.da()
B.a.i($.fr,s,t)}return t},
da(){var t,s,r,q=this.$r,p=q.indexOf("("),o=q.substring(1,p),n=q.substring(p),m=n==="()"?0:n.replace(/[^,]/g,"").length+1,l=A.e(new Array(m),u.H)
for(t=0;t<m;++t)l[t]=t
if(o!==""){s=o.split(",")
t=s.length
for(r=m;t>0;){--r;--t
B.a.i(l,r,s[t])}}return A.iR(l,u.K)}}
A.bw.prototype={
bB(){return[this.a,this.b]},
N(a,b){if(b==null)return!1
return b instanceof A.bw&&this.$s===b.$s&&J.H(this.a,b.a)&&J.H(this.b,b.b)},
gS(a){return A.eI(this.$s,this.a,this.b,B.o)}}
A.c_.prototype={
bB(){return[this.a,this.b,this.c]},
N(a,b){var t=this
if(b==null)return!1
return b instanceof A.c_&&t.$s===b.$s&&J.H(t.a,b.a)&&J.H(t.b,b.b)&&J.H(t.c,b.c)},
gS(a){var t=this
return A.eI(t.$s,t.a,t.b,t.c)}}
A.bI.prototype={
p(a){return"RegExp/"+this.a+"/"+this.b.flags},
gcl(){var t=this,s=t.c
if(s!=null)return s
s=t.b
return t.c=A.iO(t.a,s.multiline,!s.ignoreCase,s.unicode,s.dotAll,"g")},
aC(a){var t=this.b.exec(a)
if(t==null)return null
return new A.d8(t)},
b5(a,b,c){var t=b.length
if(c>t)throw A.a(A.av(c,0,t,null,null))
return new A.dY(this,b,c)},
b4(a,b){return this.b5(0,b,0)},
ca(a,b){var t,s=this.gcl()
if(s==null)s=A.h_(s)
s.lastIndex=b
t=s.exec(a)
if(t==null)return null
return new A.d8(t)},
$ieS:1,
$ilc:1}
A.d8.prototype={
gbs(){return this.b.index},
gaP(){var t=this.b
return t.index+t[0].length},
bq(a){var t=this.b
if(!(a<t.length))return A.b(t,a)
return t[a]},
$iaV:1,
$icX:1}
A.dY.prototype={
gv(a){return new A.cr(this.a,this.b,this.c)}}
A.cr.prototype={
gq(){var t=this.d
return t==null?u.e.a(t):t},
m(){var t,s,r,q,p,o,n=this,m=n.b
if(m==null)return!1
t=n.c
s=m.length
if(t<=s){r=n.a
q=r.ca(m,t)
if(q!=null){n.d=q
p=q.gaP()
if(q.b.index===p){t=!1
if(r.b.unicode){r=n.c
o=r+1
if(o<s){if(!(r>=0&&r<s))return A.b(m,r)
r=m.charCodeAt(r)
if(r>=55296&&r<=56319){if(!(o>=0))return A.b(m,o)
t=m.charCodeAt(o)
t=t>=56320&&t<=57343}}}p=(t?p+1:p)+1}n.c=p
return!0}}n.b=n.d=null
return!1},
$iW:1}
A.dT.prototype={
gaP(){return this.a+this.c.length},
bq(a){if(a!==0)A.K(A.iX(a,null))
return this.c},
$iaV:1,
gbs(){return this.a}}
A.e4.prototype={
gv(a){return new A.e5(this.a,this.b,this.c)}}
A.e5.prototype={
m(){var t,s,r=this,q=r.c,p=r.b,o=p.length,n=r.a,m=n.length
if(q+o>m){r.d=null
return!1}t=n.indexOf(p,q)
if(t<0){r.c=m+1
r.d=null
return!1}s=t+o
r.d=new A.dT(t,p)
r.c=s===r.c?s+1:s
return!0},
gq(){var t=this.d
t.toString
return t},
$iW:1}
A.fh.prototype={
a9(){var t=this.b
if(t===this)throw A.a(new A.cK("Field '"+this.a+"' has not been initialized."))
return t}}
A.bM.prototype={
ga1(a){return B.dX},
e7(a,b,c){var t=new DataView(a,b)
return t},
cE(a){return this.e7(a,0,null)},
$iaf:1,
$ibM:1}
A.cQ.prototype={
ge9(a){if(((a.$flags|0)&2)!==0)return new A.fX(a.buffer)
else return a.buffer}}
A.fX.prototype={
cE(a){var t=A.l4(this.a,0,null)
t.$flags=3
return t}}
A.dF.prototype={
ga1(a){return B.dY},
$iaf:1}
A.cl.prototype={
gD(a){return a.length},
$icH:1}
A.cP.prototype={$iL:1,$ip:1,$iQ:1}
A.dG.prototype={
ga1(a){return B.e0},
$iaf:1,
$ihZ:1}
A.cR.prototype={
ga1(a){return B.e1},
gD(a){return a.length},
$iaf:1,
$ii_:1}
A.d9.prototype={}
A.da.prototype={}
A.aM.prototype={
k(a){return A.dh(v.typeUniverse,this,a)},
ad(a){return A.jm(v.typeUniverse,this,a)}}
A.e2.prototype={}
A.e8.prototype={
p(a){return A.ax(this.a,null)}}
A.e1.prototype={
p(a){return this.a}}
A.dd.prototype={}
A.aN.prototype={
gq(){var t=this.b
return t==null?this.$ti.c.a(t):t},
dS(a,b){var t,s,r
a=A.c1(a)
b=b
t=this.a
for(;;)try{s=t(this,a,b)
return s}catch(r){b=r
a=1}},
m(){var t,s,r,q,p=this,o=null,n=0
for(;;){t=p.d
if(t!=null)try{if(t.m()){p.b=t.gq()
return!0}else p.d=null}catch(s){o=s
n=1
p.d=null}r=p.dS(n,o)
if(1===r)return!0
if(0===r){p.b=null
q=p.e
if(q==null||q.length===0){p.a=A.jg
return!1}if(0>=q.length)return A.b(q,-1)
p.a=q.pop()
n=0
o=null
continue}if(2===r){n=0
o=null
continue}if(3===r){o=p.c
p.c=null
q=p.e
if(q==null||q.length===0){p.b=null
p.a=A.jg
throw o
return!1}if(0>=q.length)return A.b(q,-1)
p.a=q.pop()
n=1
continue}throw A.a(A.j0("sync*"))}return!1},
bO(a){var t,s,r=this
if(a instanceof A.bk){t=a.a()
s=r.e
if(s==null)s=r.e=[]
B.a.j(s,r.a)
r.a=t
return 2}else{r.d=J.bB(a)
return 2}},
$iW:1}
A.bk.prototype={
gv(a){return new A.aN(this.a(),this.$ti.k("aN<1>"))}}
A.bj.prototype={
gv(a){var t=this,s=new A.bY(t,t.r,A.v(t).k("bY<1>"))
s.c=t.e
return s},
gD(a){return this.a},
ga0(a){return this.a===0},
t(a,b){var t,s
if(typeof b=="string"&&b!=="__proto__"){t=this.b
if(t==null)return!1
return u.O.a(t[b])!=null}else if(typeof b=="number"&&(b&1073741823)===b){s=this.c
if(s==null)return!1
return u.O.a(s[b])!=null}else return this.dd(b)},
dd(a){var t=this.d
if(t==null)return!1
return this.cc(t[this.c7(a)],a)>=0},
j(a,b){var t,s,r=this
A.v(r).c.a(b)
if(typeof b=="string"&&b!=="__proto__"){t=r.b
return r.c6(t==null?r.b=A.i7():t,b)}else if(typeof b=="number"&&(b&1073741823)===b){s=r.c
return r.c6(s==null?r.c=A.i7():s,b)}else return r.d_(b)},
d_(a){var t,s,r,q=this
A.v(q).c.a(a)
t=q.d
if(t==null)t=q.d=A.i7()
s=q.c7(a)
r=t[s]
if(r==null)t[s]=[q.bw(a)]
else{if(q.cc(r,a)>=0)return!1
r.push(q.bw(a))}return!0},
c6(a,b){A.v(this).c.a(b)
if(u.O.a(a[b])!=null)return!1
a[b]=this.bw(b)
return!0},
bw(a){var t=this,s=new A.e3(A.v(t).c.a(a))
if(t.e==null)t.e=t.f=s
else t.f=t.f.b=s;++t.a
t.r=t.r+1&1073741823
return s},
c7(a){return J.az(a)&1073741823},
cc(a,b){var t,s
if(a==null)return-1
t=a.length
for(s=0;s<t;++s)if(J.H(a[s].a,b))return s
return-1},
$iiQ:1}
A.e3.prototype={}
A.bY.prototype={
gq(){var t=this.d
return t==null?this.$ti.c.a(t):t},
m(){var t=this,s=t.c,r=t.a
if(t.b!==r.r)throw A.a(A.aj(r))
else if(s==null){t.d=null
return!1}else{t.d=t.$ti.k("1?").a(s.a)
t.c=s.b
return!0}},
$iW:1}
A.aU.prototype={
gv(a){return new A.au(a,a.length,A.c4(a).k("au<aU.E>"))},
a4(a,b){if(!(b>=0&&b<a.length))return A.b(a,b)
return a[b]},
ga0(a){return a.length===0},
gaK(a){return a.length!==0},
aa(a,b){var t,s
A.c4(a).k("z(aU.E)").a(b)
t=a.length
for(s=0;s<t;++s)if(b.$1(a[s]))return!0
return!1},
cU(a,b){return new A.bW(a,b.k("bW<0>"))},
p(a){return A.hK(a,"[","]")}}
A.ck.prototype={
b9(a,b){var t,s,r,q=this,p=A.v(q)
p.k("~(1,2)").a(b)
for(t=new A.b6(q,q.r,q.e,p.k("b6<1>")),p=p.y[1];t.m();){s=t.d
r=q.h(0,s)
b.$2(s,r==null?p.a(r):r)}},
gL(){var t=A.v(this),s=t.k("O<1>")
t=t.k("M<1,2>")
return A.hR(new A.O(this,s),s.ad(t).k("1(p.E)").a(new A.eF(this)),s.k("p.E"),t)},
C(a){return this.C(a)},
gD(a){return this.a},
p(a){return A.hQ(this)},
$ix:1}
A.eF.prototype={
$1(a){var t=this.a,s=A.v(t)
s.c.a(a)
t=t.h(0,a)
if(t==null)t=s.y[1].a(t)
return new A.M(a,t,s.k("M<1,2>"))},
$S(){return A.v(this.a).k("M<1,2>(1)")}}
A.eG.prototype={
$2(a,b){var t,s=this.a
if(!s.a)this.b.a+=", "
s.a=!1
s=this.b
t=A.l(a)
s.a=(s.a+=t)+": "
t=A.l(b)
s.a+=t},
$S:17}
A.bc.prototype={
ga0(a){return this.gD(this)===0},
u(a,b){var t
A.v(this).k("p<1>").a(b)
for(t=b.gv(b);t.m();)this.j(0,t.gq())},
cK(a,b,c){var t=A.v(this)
return new A.bE(this,t.ad(c).k("1(2)").a(b),t.k("@<1>").ad(c).k("bE<1,2>"))},
gaz(a){var t,s=this
if(s.gD(s)>1)throw A.a(A.hJ())
t=s.gv(s)
if(!t.m())throw A.a(A.bH())
return t.gq()},
p(a){return A.hK(this,"{","}")},
bX(a,b){var t,s
A.v(this).k("1(1,1)").a(b)
t=this.gv(this)
if(!t.m())throw A.a(A.bH())
s=t.gq()
while(t.m())s=b.$2(s,t.gq())
return s},
A(a,b){var t,s,r=this.gv(this)
if(!r.m())return""
t=J.b1(r.gq())
if(!r.m())return t
if(b.length===0){s=t
do s+=A.l(r.gq())
while(r.m())}else{s=t
do s=s+b+A.l(r.gq())
while(r.m())}return s.charCodeAt(0)==0?s:s},
aa(a,b){var t
A.v(this).k("z(1)").a(b)
for(t=this.gv(this);t.m();)if(b.$1(t.gq()))return!0
return!1},
$iL:1,
$ip:1,
$iaq:1}
A.dc.prototype={}
A.dt.prototype={}
A.fc.prototype={
a_(a){var t,s,r,q,p=a.length,o=A.hT(0,null,p)
if(o===0)return new Uint8Array(0)
t=o*3
s=new Uint8Array(t)
r=new A.fY(s)
if(r.dm(a,0,o)!==o){q=o-1
if(!(q>=0&&q<p))return A.b(a,q)
r.bN()}return new Uint8Array(s.subarray(0,A.lX(0,r.b,t)))}}
A.fY.prototype={
bN(){var t,s=this,r=s.c,q=s.b,p=s.b=q+1
r.$flags&2&&A.U(r)
t=r.length
if(!(q<t))return A.b(r,q)
r[q]=239
q=s.b=p+1
if(!(p<t))return A.b(r,p)
r[p]=191
s.b=q+1
if(!(q<t))return A.b(r,q)
r[q]=189},
e6(a,b){var t,s,r,q,p,o=this
if((b&64512)===56320){t=65536+((a&1023)<<10)|b&1023
s=o.c
r=o.b
q=o.b=r+1
s.$flags&2&&A.U(s)
p=s.length
if(!(r<p))return A.b(s,r)
s[r]=t>>>18|240
r=o.b=q+1
if(!(q<p))return A.b(s,q)
s[q]=t>>>12&63|128
q=o.b=r+1
if(!(r<p))return A.b(s,r)
s[r]=t>>>6&63|128
o.b=q+1
if(!(q<p))return A.b(s,q)
s[q]=t&63|128
return!0}else{o.bN()
return!1}},
dm(a,b,c){var t,s,r,q,p,o,n,m,l=this
if(b!==c){t=c-1
if(!(t>=0&&t<a.length))return A.b(a,t)
t=(a.charCodeAt(t)&64512)===55296}else t=!1
if(t)--c
for(t=l.c,s=t.$flags|0,r=t.length,q=a.length,p=b;p<c;++p){if(!(p<q))return A.b(a,p)
o=a.charCodeAt(p)
if(o<=127){n=l.b
if(n>=r)break
l.b=n+1
s&2&&A.U(t)
t[n]=o}else{n=o&64512
if(n===55296){if(l.b+4>r)break
n=p+1
if(!(n<q))return A.b(a,n)
if(l.e6(o,a.charCodeAt(n)))p=n}else if(n===56320){if(l.b+3>r)break
l.bN()}else if(o<=2047){n=l.b
m=n+1
if(m>=r)break
l.b=m
s&2&&A.U(t)
if(!(n<r))return A.b(t,n)
t[n]=o>>>6|192
l.b=m+1
t[m]=o&63|128}else{n=l.b
if(n+2>=r)break
m=l.b=n+1
s&2&&A.U(t)
if(!(n<r))return A.b(t,n)
t[n]=o>>>12|224
n=l.b=m+1
if(!(m<r))return A.b(t,m)
t[m]=o>>>6&63|128
l.b=n+1
if(!(n<r))return A.b(t,n)
t[n]=o&63|128}}}return p}}
A.a1.prototype={
J(a){var t,s,r=this,q=r.c
if(q===0)return r
t=!r.a
s=r.b
q=A.am(q,s)
return new A.a1(q===0?!1:t,s,q)},
dg(a){var t,s,r,q,p,o,n,m=this.c
if(m===0)return $.Z()
t=m+a
s=this.b
r=new Uint16Array(t)
for(q=m-1,p=s.length;q>=0;--q){o=q+a
if(!(q<p))return A.b(s,q)
n=s[q]
if(!(o>=0&&o<t))return A.b(r,o)
r[o]=n}p=this.a
o=A.am(t,r)
return new A.a1(o===0?!1:p,r,o)},
dh(a){var t,s,r,q,p,o,n,m,l=this,k=l.c
if(k===0)return $.Z()
t=k-a
if(t<=0)return l.a?$.iu():$.Z()
s=l.b
r=new Uint16Array(t)
for(q=s.length,p=a;p<k;++p){o=p-a
if(!(p>=0&&p<q))return A.b(s,p)
n=s[p]
if(!(o<t))return A.b(r,o)
r[o]=n}o=l.a
n=A.am(t,r)
m=new A.a1(n===0?!1:o,r,n)
if(o)for(p=0;p<a;++p){if(!(p<q))return A.b(s,p)
if(s[p]!==0)return m.a2(0,$.a9())}return m},
aw(a,b){var t,s,r,q,p,o=this
if(b<0)throw A.a(A.bo("shift-amount must be posititve "+b))
t=o.c
if(t===0)return o
s=B.b.I(b,16)
if(B.b.U(b,16)===0)return o.dg(s)
r=t+s+1
q=new Uint16Array(r)
A.j9(o.b,t,b,q)
t=o.a
p=A.am(r,q)
return new A.a1(p===0?!1:t,q,p)},
bZ(a,b){var t,s,r,q,p,o,n,m,l,k=this
if(b<0)throw A.a(A.bo("shift-amount must be posititve "+b))
t=k.c
if(t===0)return k
s=B.b.I(b,16)
r=B.b.U(b,16)
if(r===0)return k.dh(s)
q=t-s
if(q<=0)return k.a?$.iu():$.Z()
p=k.b
o=new Uint16Array(q)
A.bv(p,t,b,o)
t=k.a
n=A.am(q,o)
m=new A.a1(n===0?!1:t,o,n)
if(t){t=p.length
if(!(s>=0&&s<t))return A.b(p,s)
if((p[s]&B.b.aw(1,r)-1)!==0)return m.a2(0,$.a9())
for(l=0;l<s;++l){if(!(l<t))return A.b(p,l)
if(p[l]!==0)return m.a2(0,$.a9())}}return m},
n(a,b){var t,s
u.cl.a(b)
t=this.a
if(t===b.a){s=A.as(this.b,this.c,b.b,b.c)
return t?0-s:s}return t?-1:1},
bt(a,b){var t,s,r,q=this,p=q.c,o=a.c
if(p<o)return a.bt(q,b)
if(p===0)return $.Z()
if(o===0)return q.a===b?q:q.J(0)
t=p+1
s=new Uint16Array(t)
A.aY(q.b,p,a.b,o,s)
r=A.am(t,s)
return new A.a1(r===0?!1:b,s,r)},
aX(a,b){var t,s,r,q=this,p=q.c
if(p===0)return $.Z()
t=a.c
if(t===0)return q.a===b?q:q.J(0)
s=new Uint16Array(p)
A.T(q.b,p,a.b,t,s)
r=A.am(p,s)
return new A.a1(r===0?!1:b,s,r)},
H(a,b){var t,s,r=this,q=r.c
if(q===0)return b
t=b.c
if(t===0)return r
s=r.a
if(s===b.a)return r.bt(b,s)
if(A.as(r.b,q,b.b,t)>=0)return r.aX(b,s)
return b.aX(r,!s)},
a2(a,b){var t,s,r=this,q=r.c
if(q===0)return b.J(0)
t=b.c
if(t===0)return r
s=r.a
if(s!==b.a)return r.bt(b,s)
if(A.as(r.b,q,b.b,t)>=0)return r.aX(b,s)
return b.aX(r,!s)},
l(a,b){var t,s,r,q,p,o,n,m=this.c,l=b.c
if(m===0||l===0)return $.Z()
t=m+l
s=this.b
r=b.b
q=new Uint16Array(t)
for(p=r.length,o=0;o<l;){if(!(o<p))return A.b(r,o)
A.ja(r[o],s,0,q,o,m);++o}p=this.a!==b.a
n=A.am(t,q)
return new A.a1(n===0?!1:p,q,n)},
aO(a){var t,s,r,q
if(this.c<a.c)return $.Z()
this.c9(a)
t=$.i2.a9()-$.d7.a9()
s=A.cs($.i1.a9(),$.d7.a9(),$.i2.a9(),t)
r=A.am(t,s)
q=new A.a1(!1,s,r)
return this.a!==a.a&&r>0?q.J(0):q},
bJ(a){var t,s,r,q=this
if(q.c<a.c)return q
q.c9(a)
t=A.cs($.i1.a9(),0,$.d7.a9(),$.d7.a9())
s=A.am($.d7.a9(),t)
r=new A.a1(!1,t,s)
if($.i3.a9()>0)r=r.bZ(0,$.i3.a9())
return q.a&&r.c>0?r.J(0):r},
c9(a){var t,s,r,q,p,o,n,m,l,k,j,i,h,g,f,e,d=this,c=d.c
if(c===$.j6&&a.c===$.j8&&d.b===$.j5&&a.b===$.j7)return
t=a.b
s=a.c
r=s-1
if(!(r>=0&&r<t.length))return A.b(t,r)
q=16-B.b.gan(t[r])
if(q>0){p=new Uint16Array(s+5)
o=A.i5(t,s,q,p)
n=new Uint16Array(c+5)
m=A.i5(d.b,c,q,n)}else{n=A.cs(d.b,0,c,c+2)
o=s
p=t
m=c}r=o-1
if(!(r>=0&&r<p.length))return A.b(p,r)
l=p[r]
k=m-o
j=new Uint16Array(m)
i=A.i4(p,o,k,j)
h=m+1
r=n.$flags|0
if(A.as(n,m,j,i)>=0){r&2&&A.U(n)
if(!(m>=0&&m<n.length))return A.b(n,m)
n[m]=1
A.T(n,h,j,i,n)}else{r&2&&A.U(n)
if(!(m>=0&&m<n.length))return A.b(n,m)
n[m]=0}r=o+2
g=new Uint16Array(r)
if(!(o>=0&&o<r))return A.b(g,o)
g[o]=1
A.T(g,o+1,p,o,g)
f=m-1
for(r=n.length;k>0;){e=A.lq(l,n,f);--k
A.ja(e,g,0,n,k,o)
if(!(f>=0&&f<r))return A.b(n,f)
if(n[f]<e){i=A.i4(g,o,k,j)
A.T(n,h,j,i,n)
while(--e,n[f]<e)A.T(n,h,j,i,n)}--f}$.j5=d.b
$.j6=c
$.j7=t
$.j8=s
$.i1.b=n
$.i2.b=h
$.d7.b=o
$.i3.b=q},
gS(a){var t,s,r,q,p=new A.fe(),o=this.c
if(o===0)return 6707
t=this.a?83585:429689
for(s=this.b,r=s.length,q=0;q<o;++q){if(!(q<r))return A.b(s,q)
t=p.$2(t,s[q])}return new A.ff().$1(t)},
N(a,b){if(b==null)return!1
return b instanceof A.a1&&this.n(0,b)===0},
gan(a){var t,s,r,q,p,o,n=this.c
if(n===0)return 0
t=this.b
s=n-1
r=t.length
if(!(s>=0&&s<r))return A.b(t,s)
q=t[s]
p=16*s+B.b.gan(q)
if(!this.a)return p
if((q&q-1)!==0)return p
for(o=n-2;o>=0;--o){if(!(o<r))return A.b(t,o)
if(t[o]!==0)return p}return p-1},
al(a,b){if(b.c===0)throw A.a(B.m)
return this.aO(b)},
cM(a,b){if(b.c===0)throw A.a(B.m)
return this.bJ(b)},
U(a,b){var t
if(b.c===0)throw A.a(B.m)
t=this.bJ(b)
if(t.a)t=b.a?t.a2(0,b):t.H(0,b)
return t},
au(a){var t,s
if(a<0)throw A.a(A.bo("Exponent must not be negative: "+a))
if(a===0)return $.a9()
t=$.a9()
for(s=this;a!==0;){if((a&1)===1)t=t.l(0,s)
a=B.b.aG(a,1)
if(a!==0)s=s.l(0,s)}return t},
cV(a,b){var t=this
if(t.c===0)return b.a?b.J(0):b
if(b.c===0)return t.a?t.J(0):t
return A.lp(t,b,!1)},
aN(a){var t,s,r,q
for(t=this.c-1,s=this.b,r=s.length,q=0;t>=0;--t){if(!(t<r))return A.b(s,t)
q=q*65536+s[t]}return this.a?-q:q},
p(a){var t,s,r,q,p,o=this,n=o.c
if(n===0)return"0"
if(n===1){if(o.a){n=o.b
if(0>=n.length)return A.b(n,0)
return B.b.p(-n[0])}n=o.b
if(0>=n.length)return A.b(n,0)
return B.b.p(n[0])}t=A.e([],u.s)
n=o.a
s=n?o.J(0):o
while(s.c>1){r=$.it()
if(r.c===0)A.K(B.m)
q=s.bJ(r).p(0)
B.a.j(t,q)
p=q.length
if(p===1)B.a.j(t,"000")
if(p===2)B.a.j(t,"00")
if(p===3)B.a.j(t,"0")
s=s.aO(r)}r=s.b
if(0>=r.length)return A.b(r,0)
B.a.j(t,B.b.p(r[0]))
if(n)B.a.j(t,"-")
return new A.bP(t,u.bJ).ek(0)},
$iei:1,
$ia3:1}
A.fe.prototype={
$2(a,b){a=a+b&536870911
a=a+((a&524287)<<10)&536870911
return a^a>>>6},
$S:23}
A.ff.prototype={
$1(a){a=a+((a&67108863)<<3)&536870911
a^=a>>>11
return a+((a&16383)<<15)&536870911},
$S:31}
A.S.prototype={}
A.dm.prototype={
p(a){var t=this.a
if(t!=null)return"Assertion failed: "+A.eu(t)
return"Assertion failed"}}
A.d2.prototype={}
A.aS.prototype={
gbz(){return"Invalid argument"+(!this.a?"(s)":"")},
gby(){return""},
p(a){var t=this,s=t.c,r=s==null?"":" ("+s+")",q=t.d,p=q==null?"":": "+q,o=t.gbz()+r+p
if(!t.a)return o
return o+t.gby()+": "+A.eu(t.gbU())},
gbU(){return this.b}}
A.cW.prototype={
gbU(){return A.jr(this.b)},
gbz(){return"RangeError"},
gby(){var t,s=this.e,r=this.f
if(s==null)t=r!=null?": Not less than or equal to "+A.l(r):""
else if(r==null)t=": Not greater than or equal to "+A.l(s)
else if(r>s)t=": Not in inclusive range "+A.l(s)+".."+A.l(r)
else t=r<s?": Valid value range is empty":": Only valid value is "+A.l(s)
return t}}
A.dx.prototype={
gbU(){return A.c1(this.b)},
gbz(){return"RangeError"},
gby(){if(A.c1(this.b)<0)return": index must not be negative"
var t=this.f
if(t===0)return": no indices are valid"
return": index should be less than "+t},
gD(a){return this.f}}
A.d3.prototype={
p(a){return"Unsupported operation: "+this.a}}
A.dW.prototype={
p(a){return"UnimplementedError: "+this.a}}
A.co.prototype={
p(a){return"Bad state: "+this.a}}
A.ds.prototype={
p(a){var t=this.a
if(t==null)return"Concurrent modification during iteration."
return"Concurrent modification during iteration: "+A.eu(t)+"."}}
A.dI.prototype={
p(a){return"Out of Memory"},
$iS:1}
A.d_.prototype={
p(a){return"Stack Overflow"},
$iS:1}
A.fn.prototype={
p(a){return"Exception: "+this.a}}
A.ew.prototype={
p(a){var t=this.a,s=""!==t?"FormatException: "+t:"FormatException",r=this.b
if(typeof r=="string"){if(r.length>78)r=B.c.a8(r,0,75)+"..."
return s+"\n"+r}else return s}}
A.dy.prototype={
p(a){return"IntegerDivisionByZeroException"},
$iS:1}
A.p.prototype={
A(a,b){var t,s,r=this.gv(this)
if(!r.m())return""
t=J.b1(r.gq())
if(!r.m())return t
if(b.length===0){s=t
do s+=J.b1(r.gq())
while(r.m())}else{s=t
do s=s+b+J.b1(r.gq())
while(r.m())}return s.charCodeAt(0)==0?s:s},
gD(a){var t,s=this.gv(this)
for(t=0;s.m();)++t
return t},
ga0(a){return!this.gv(this).m()},
gaz(a){var t,s=this.gv(this)
if(!s.m())throw A.a(A.bH())
t=s.gq()
if(s.m())throw A.a(A.hJ())
return t},
a4(a,b){var t,s
A.hS(b,"index")
t=this.gv(this)
for(s=b;t.m();){if(s===0)return t.gq();--s}throw A.a(A.hI(b,b-s,this,"index"))},
p(a){return A.kW(this,"(",")")}}
A.M.prototype={
p(a){return"MapEntry("+A.l(this.a)+": "+A.l(this.b)+")"}}
A.b9.prototype={
gS(a){return A.t.prototype.gS.call(this,0)},
p(a){return"null"}}
A.t.prototype={$it:1,
N(a,b){return this===b},
gS(a){return A.cV(this)},
p(a){return"Instance of '"+A.dM(this)+"'"},
ga1(a){return A.mP(this)},
toString(){return this.p(this)}}
A.al.prototype={
gD(a){return this.a.length},
p(a){var t=this.a
return t.charCodeAt(0)==0?t:t}}
A.hl.prototype={
$1(a){return u.eq.a(a).b},
$S:38}
A.f0.prototype={
bV(a){var t=u.N
return new A.dv(u.f.a(a),this.b.a,this.c.w,this.e,A.e([],u.d),A.e([],u.s),A.o(t,u.bK),A.o(t,u.X),A.a_(t))},
gbh(){var t,s=this,r=s.f
if(r===$){t=A.aP(A.aR(B.d.a_(A.N(s.b.b))))
s.f!==$&&A.cA()
s.f=t
r=t}return r},
b3(a,b){var t,s,r
u.f.a(b)
t=u.N
s=u.X
r=A.bK(b,t,s)
r.i(0,"calculationHash",a)
r.i(0,"outputHash",A.aP(A.aR(B.d.a_(A.N(A.j(["calculation",a,"output",b],t,s))))))
return r},
aE(a){var t,s,r,q,p,o=this,n="/input",m="lesson",l="student",k="trial",j="institution",i=A.u(a,n,"\u5355\u8282\u8bfe\u8f93\u5165")
A.D(i,B.d8,n,"\u5355\u8282\u8bfe\u8f93\u5165")
t=A.u(i.h(0,m),A.f(n,m),"\u8bfe\u6b21")
s=i.h(0,l)==null?null:A.u(i.h(0,l),A.f(n,l),"\u5b66\u751f")
r=o.d
q=A.bK(r.be(t,A.f(n,m)),u.N,u.X)
q.u(0,r.cX(s,A.f(n,l)))
q.u(0,o.dL(s,A.f(n,l)))
q.u(0,o.bC(i.h(0,"grade"),t,s,null,A.f(n,"grade")))
p=i.h(0,k)
if(p==null)p=t.h(0,k)
q.u(0,r.bo(p,A.f(n,k)))
q.u(0,r.bS(i.h(0,j),A.f(n,j)))
return o.cp(q)},
dL(a,b){var t
u.b.a(a)
t=new A.f5(a==null?B.e:a,b)
return A.j(["student.priorRegularHours",t.$1("priorRegularHours"),"student.priorRegularHoursHere",t.$1("priorRegularHoursHere"),"student.priorRegularHoursGroup",t.$1("priorRegularHoursGroup")],u.N,u.X)},
bC(a,b,c,d,e){var t,s,r,q=null,p="\u5e74\u7ea7",o="gradeKey"
u.f.a(b)
t=u.b
t.a(c)
t.a(d)
if(a!=null){s=A.u(a,e,p)
A.D(s,B.a1,e,p)
return A.j(["grade.key",A.F(s,"key",e,p),"grade.label",A.F(s,"label",e,p)],u.N,u.X)}t=b.h(0,o)
if(t==null)t=c==null?q:c.h(0,o)
A.aO(t)
if(t==null)r=q
else r=d==null?q:d.h(0,t)
return A.j(["grade.key",t,"grade.label",typeof r=="string"?r:q],u.N,u.X)},
cp(a){var t,s,r,q,p,o,n,m,l,k,j,i,h=this,g=u.f
g.a(a)
t=h.bV(a)
s=h.dK(t,a)
r=u.N
q=u.X
p=A.o(r,q)
for(o=t.x,o=new A.a7(o,A.v(o).k("a7<1,2>")).gv(0);o.m();){n=o.d
p.i(0,n.a,A.eb(n.b))}o=A.o(r,q)
for(m=t.y,m=A.i6(m,m.r,A.v(m).c),l=h.b.b,k=m.$ti.c;m.m();){j=m.d
if(j==null)j=k.a(j)
if(l.C(j))o.i(0,j,l.h(0,j))}i=A.j(["data",p,"params",o],r,g)
g=A.o(r,q)
g.i(0,"lessonId",a.h(0,"lesson.id"))
g.i(0,"branch",s.a)
g.u(0,A.jW(s.b))
g.i(0,"usedInputs",i)
return h.b3(A.h4(i,h.a.e,h.gbh(),"session"),g)},
dK(a,b){var t,s,r,q,p,o,n,m,l,k,j=this,i="lesson.type",h="lesson.noShow"
u.f.a(b)
t=A.w(b.h(0,i))
s=J.H(b.h(0,h),!0)
r=B.aW.h(0,t)
r.toString
if(s)q="noShow"
else q=r
p=a.x
p.i(0,i,t)
p.i(0,h,s)
o=j.a.as.h(0,q)
n=j.e
if(n!=null)n.e.j(0,q)
if(o==null){if(s)return new A.cu(q,B.aB)
throw A.a(A.d("E_NO_BRANCH","\u89c4\u5219\u5305\u6ca1\u6709\u58f0\u660e"+A.l(B.i.h(0,q))+"\uff08session."+q+"\uff09\uff0c\u65e0\u6cd5\u4e3a"+A.l(B.R.h(0,t))+"\u8ba1\u4ef7","/session",null))}if(s){a.saT(A.bK(b,u.N,u.X))
n=a.w
n.i(0,"normalAmount",new A.f3(j,a,b,r))
n.i(0,"regularAmount",new A.f4(j,a,b))}m=A.e([],u.g)
for(r=o.b,n=r.length,l=0;l<r.length;r.length===n||(0,A.i)(r),++l){k=A.ii(r[l],a)
if(k!=null)B.a.j(m,k)}p.i(0,h,s)
return new A.cu(q,m)},
c1(a,b,c){var t,s,r,q,p,o,n,m,l,k,j,i
u.f.a(b)
t=this.a.as.h(0,c)
if(t==null)return null
s=a.a
o=A.bK(b,u.N,u.X)
o.i(0,"lesson.noShow",!1)
a.saT(o)
try{r=$.G()
for(o=t.b,n=o.length,m=0;m<o.length;o.length===n||(0,A.i)(o),++m){q=o[m]
p=A.ii(q,a)
if(p!=null){l=r
k=p.b
j=k.b
i=l.a.l(0,j)
l=l.b
r=A.r(i.H(0,k.a.l(0,l)),l.l(0,j))}}o=r
return o}finally{a.saT(s)}},
av(e9){var t,s,r,q,p,o,n,m,l,k,j,i,h,g,f,e,d,c,b,a,a0,a1,a2,a3,a4,a5,a6,a7,a8,a9,b0,b1,b2,b3,b4,b5,b6,b7,b8,b9,c0,c1,c2,c3,c4,c5,c6,c7,c8,c9,d0,d1,d2,d3,d4=this,d5="/input",d6="lessons",d7="students",d8=null,d9="grades",e0="institution",e1="~",e2="~0",e3="/",e4="~1",e5="\u8bfe\u6b21",e6="E_INPUT",e7="lesson.institutionId",e8=A.u(e9,d5,"\u6279\u91cf\u8bfe\u6b21\u8f93\u5165")
A.D(e8,B.d6,d5,"\u6279\u91cf\u8bfe\u6b21\u8f93\u5165")
o=d4.a
n=A.jJ(e8.h(0,d6),A.f(d5,d6),o,d4.c)
m=e8.h(0,d7)==null?B.e:A.u(e8.h(0,d7),A.f(d5,d7),d7)
l=e8.h(0,d9)==null?d8:A.u(e8.h(0,d9),A.f(d5,d9),d9)
k=d4.d
j=k.bS(e8.h(0,e0),A.f(d5,e0))
i=A.aO(j.h(0,"institution.id"))
h=A.e([],u.ag)
g=u.N
f=A.a_(g)
for(e=0;e<n.length;++e){d=A.h(d6,e1,e2)
c=A.h(d,e3,e4)
d=A.h(""+e,e1,e2)
b="/input/"+c+"/"+A.h(d,e3,e4)
if(!(e<n.length))return A.b(n,e)
a=A.u(n[e],b,e5)
a0=A.A(a,"id",b,e5)
if(!f.j(0,a0))throw A.a(A.d(e6,"\u8bfe\u6b21 id\u300c"+a0+"\u300d\u91cd\u590d",A.f(b,"id"),d8))
a1=A.A(a,"studentId",b,e5)
if(m.h(0,a1)==null)a2=d8
else{d=m.h(0,a1)
a3=A.h(d7,e1,e2)
c=A.h(a3,e3,e4)
a3=A.h(a1,e1,e2)
a2=A.u(d,"/input/"+c+"/"+A.h(a3,e3,e4),"\u5b66\u751f")}d=A.ip(a,b)
a3=A.hs(a,"price",b,e5)
B.a.j(h,new A.be(a0,b,a,a1,a2,d,a3!==!1))}B.a.a6(h,new A.f7())
for(e=1;d=h.length,e<d;++e){d=e-1
if(h[e].f.n(0,h[d].f)===0){q=h.length
if(!(e<q))return A.b(h,e)
o=h[e]
if(!(d<q))return A.b(h,d)
throw A.a(A.d(e6,"\u8bfe\u6b21\u300c"+o.a+"\u300d\u4e0e\u300c"+h[d].a+"\u300d\u7684\u8ba1\u4ef7\u952e\u5b8c\u5168\u76f8\u540c\uff0c\u65e0\u6cd5\u786e\u5b9a\u5148\u540e",o.b,d8))}}a4=d4.e
if(a4!=null){a5=A.a_(g)
for(a6=0;a6<h.length;h.length===d||(0,A.i)(h),++a6){a7=h[a6]
a8=a7.f.a
if(!a5.j(0,a7.d+"|"+a8.a+"|"+a8.b))a4.x=!0}}d=u.G
a9=A.o(g,d)
b0=A.o(g,d)
b1=A.o(g,d)
t=A.e([],u.d)
for(d=h.length,a3=u.X,b2=u.V,a6=0;a6<h.length;h.length===d||(0,A.i)(h),++a6){s=h[a6]
b3=d4.d4(s.e,s.b)
b4=k.be(s.c,s.b)
b5=A.aO(b4.h(0,e7))
if(b5==null)b5=i
b6=A.aO(s.c.h(0,"groupId"))
b7=b5==null
b8=b7?d8:s.d+"|"+b5
if(b7&&b6==null)b9=d8
else{b7=s.d
c0=b6==null?"i:"+A.l(b5):"g:"+b6
b9=b7+"|"+c0}c1=a9.h(0,s.d)
if(c1==null)c1=b3.a
b7=b8==null
if(b7)c2=d8
else{c0=b0.h(0,b8)
if(c0==null)c0=b3.b.h(0,b5)
c2=c0==null?$.G():c0}c0=b9==null
if(c0)c3=d8
else{c4=b1.h(0,b9)
if(c4==null)c4=b6==null?b3.b.h(0,b5):b3.c.h(0,b6)
c3=c4==null?$.G():c4}if(s.r){c4=A.aT(g,a3)
c4.u(0,b4)
c4.i(0,e7,b5)
c5=s.e
c6=A.h(d7,e1,e2)
c4.u(0,k.aW(c5,"/input/"+A.h(c6,e3,e4),s.d))
c4.i(0,"student.priorRegularHours",c1)
c4.i(0,"student.priorRegularHoursHere",c2)
c4.i(0,"student.priorRegularHoursGroup",c3)
c5=s.c.h(0,"grade")
c6=s.c
c7=s.e
c8=s.b
c9=A.h("grade",e1,e2)
c4.u(0,d4.bC(c5,c6,c7,l,c8+"/"+A.h(c9,e3,e4)))
c5=s.c.h(0,"trial")
c6=s.b
c7=A.h("trial",e1,e2)
c4.u(0,k.bo(c5,c6+"/"+A.h(c7,e3,e4)))
c4.u(0,j)
r=c4
try{c4=d4.cp(r)
c5=A.aT(g,a3)
c5.u(0,c4)
q=c5
c5=s.f
J.hF(q,"pricingKey",A.j(["utc",c5.a.c,"clock",c5.b,"id",c5.c],g,a3))
J.b0(t,q)}catch(d0){q=A.aI(d0)
if(q instanceof A.I){p=q
throw A.a(A.d(p.a,"\u8bfe\u6b21\u300c"+s.a+"\u300d\uff1a"+p.b,p.c,p.d))}else throw d0}}if(J.H(b4.h(0,"lesson.type"),"regular")&&!J.H(b4.h(0,"lesson.noShow"),!0)){d1=b2.a(b4.h(0,"lesson.hours"))
if(d1==null)throw A.a(A.d(e6,"\u6b63\u5f0f\u8bfe\u300c"+s.a+"\u300d\u7f3a\u5c11\u65f6\u957f\uff0c\u65e0\u6cd5\u7d2f\u8ba1\u5b66\u751f\u8bfe\u65f6",s.b,d8))
c4=s.d
c5=d1.b
c6=c1.a.l(0,c5)
c7=d1.a
c8=c1.b
a9.i(0,c4,A.r(c6.H(0,c7.l(0,c8)),c8.l(0,c5)))
if(!b7){b7=c2.a.l(0,c5)
c4=c2.b
b0.i(0,b8,A.r(b7.H(0,c7.l(0,c4)),c4.l(0,c5)))}if(!c0){b7=c3.a.l(0,c5)
c0=c3.b
b1.i(0,b9,A.r(b7.H(0,c7.l(0,c0)),c0.l(0,c5)))}}}q=A.o(g,a3)
for(k=t,d=k.length,a6=0;a6<k.length;k.length===d||(0,A.i)(k),++a6){d2=k[a6]
q.i(0,A.w(d2.h(0,"lessonId")),d2.h(0,"amounts"))}d3=A.j(["lessons",t,"byLesson",q],g,a3)
return d4.b3(A.h4(e8,o.e,d4.gbh(),"sessions"),d3)},
d4(a,b){var t,s,r,q,p,o="base",n="\u8d77\u59cb\u7d2f\u8ba1\u8bfe\u65f6"
u.b.a(a)
t=a==null?null:a.h(0,o)
if(t==null)return new A.dZ($.G(),B.T,B.T)
s=A.u(t,A.f(b,o),n)
A.D(s,B.dj,A.f(b,o),n)
r=A.f(b,o)
q=new A.f1(s,r)
p=A.bA(s,"all",r,n)
if(p==null)p=$.G()
if(p.a.a)throw A.a(A.d("E_INPUT","\u8d77\u59cb\u7d2f\u8ba1\u8bfe\u65f6\u5fc5\u987b\u662f\u975e\u8d1f\u6570\u5b57",A.f(r,"all"),null))
return new A.dZ(p,q.$1("institutions"),q.$1("groups"))},
aR(g0){var t,s,r,q,p,o,n,m,l,k,j,i,h,g,f,e,d,c,b,a,a0,a1,a2,a3,a4,a5,a6,a7,a8,a9,b0,b1,b2,b3,b4,b5,b6,b7,b8,b9,c0,c1,c2,c3,c4,c5,c6,c7,c8,c9,d0,d1,d2,d3,d4,d5,d6,d7,d8=this,d9=null,e0="/input",e1="\u671f\u95f4\u8f93\u5165",e2="timezone",e3="E_DATE",e4="E_TIMEZONE",e5="period",e6="\u671f\u95f4",e7="group",e8="groupLessons",e9="students",f0="grades",f1="~",f2="~0",f3="/",f4="~1",f5="student",f6="lines",f7="institution",f8=d8.a,f9=f8.ax
if(f9==null)throw A.a(A.d("E_NO_STAGE","\u89c4\u5219\u5305\u6ca1\u6709\u671f\u95f4\u9636\u6bb5\uff08period \u6216 monthly\uff09","/period",d9))
o=A.u(g0,e0,e1)
A.D(o,B.dy,e0,e1)
n=f9.a
m=A.A(o,e2,e0,e1)
l=$.hE()
if(!l.b.test(m))throw A.a(A.d(e3,"\u671f\u95f4\u65f6\u533a\u300c"+m+"\u300d\u4e0d\u662f\u6709\u6548\u7684 IANA \u65f6\u533a\u540d",A.f(e0,e2),d9))
l=n.b
k=l!=="account_frozen"
if(k&&l!==m)throw A.a(A.d(e4,"\u89c4\u5219\u8981\u6c42\u671f\u95f4\u65f6\u533a\u4e3a "+l+"\uff0c\u8f93\u5165\u7684\u671f\u95f4\u65f6\u533a\u662f "+m,A.f(e0,e2),d9))
j=A.u(o.h(0,e5),A.f(e0,e5),e6)
A.D(j,B.dT,A.f(e0,e5),e6)
i=A.F(j,"key",A.f(e0,e5),e6)
h=n.cP(A.F(j,"date",A.f(e0,e5),e6),i,A.f(e0,e5),m)
i=f8.y
g=i==="group"
f=g?e8:"lessons"
e=g?"lessons":e8
if(o.h(0,e)!=null){f8=g?"\u8ba1\u85aa\u7ec4\u7ea7":"\u673a\u6784\u7ea7"
throw A.a(A.d("E_INPUT",f8+"\u89c4\u5219\u53ea\u8bfb\u53d6 "+f+"\uff0c\u4e0d\u80fd\u63d0\u4f9b "+e,A.f(e0,e),d9))}d=o.h(0,e9)==null?B.e:A.u(o.h(0,e9),A.f(e0,e9),e9)
c=o.h(0,f0)==null?d9:A.u(o.h(0,f0),A.f(e0,f0),f0)
b=A.jJ(o.h(0,f),A.f(e0,f),f8,d8.c)
a=u.d
a0=A.e([],a)
a1=u.s
a2=A.e([],a1)
a3=A.e([],u.ab)
a4=u.N
a5=A.a_(a4)
for(a6=d8.d,a7=u.X,a8=h.c,a9=h.d,b0=0;b0<b.length;++b0){b1=A.h(f,f1,f2)
b2=A.h(b1,f3,f4)
b1=A.h(""+b0,f1,f2)
b3="/input/"+b2+"/"+A.h(b1,f3,f4)
if(!(b0<b.length))return A.b(b,b0)
b4=A.u(b[b0],b3,"\u8bfe\u6b21")
b5=A.A(b4,"id",b3,"\u8bfe\u6b21")
if(!a5.j(0,b5))throw A.a(A.d("E_INPUT","\u8bfe\u6b21 id\u300c"+b5+"\u300d\u91cd\u590d",A.f(b3,"id"),d9))
b6=a6.be(b4,b3)
b7=A.aO(b6.h(0,"lesson.date"))
if(b7==null)throw A.a(A.d(e3,"\u8bfe\u6b21\u300c"+b5+"\u300d\u7f3a\u5c11\u51bb\u7ed3\u7684\u672c\u5730\u65e5\u671f date\uff0c\u65e0\u6cd5\u5224\u65ad\u6240\u5c5e\u671f\u95f4",b3,d9))
b8=A.aO(b6.h(0,"lesson.timezone"))
if(k&&b8!=null&&b8!==l)throw A.a(A.d(e4,"\u8bfe\u6b21\u300c"+b5+"\u300d\u51bb\u7ed3\u7684\u65f6\u533a\u662f "+b8+"\uff0c\u89c4\u5219\u8981\u6c42\u6309 "+l+" \u5f52\u671f\uff1b\u5f15\u64ce\u4e0d\u505a\u65f6\u533a\u6362\u7b97",A.f(b3,e2),d9))
b1=A.h("date",f1,f2)
b2=A.h(b1,f3,f4)
b1=b3+"/"
b9=A.ap(b7)
if(b9==null)A.K(A.d(e3,"\u65e5\u671f\u300c"+b7+"\u300d\u4e0d\u662f\u6709\u6548\u7684 YYYY-MM-DD \u65e5\u671f",b1+b2,d9))
if(!(B.b.n(b9.gE(),a8.gE())>=0&&B.b.n(b9.gE(),a9.gE())<0)){B.a.j(a2,b5)
continue}B.a.j(a3,b9)
c0=A.aO(b4.h(0,"studentId"))
c1=b4.h(0,f5)
if(c1!=null){c2=A.h(f5,f1,f2)
c3=A.u(c1,b1+A.h(c2,f3,f4),"\u5b66\u751f")}else if(c0!=null&&d.h(0,c0)!=null){c2=d.h(0,c0)
c4=A.h(e9,f1,f2)
b2=A.h(c4,f3,f4)
c4=A.h(c0,f1,f2)
c2=A.u(c2,"/input/"+b2+"/"+A.h(c4,f3,f4),"\u5b66\u751f")
c3=c2}else c3=d9
c2=A.aT(a4,a7)
c2.u(0,b6)
c4=A.h(f5,f1,f2)
c2.u(0,a6.aW(c3,b1+A.h(c4,f3,f4),c0))
c4=b4.h(0,"grade")
c5=A.h("grade",f1,f2)
c2.u(0,d8.bC(c4,b4,c3,c,b1+A.h(c5,f3,f4)))
c4=b4.h(0,"trial")
c5=A.h("trial",f1,f2)
c2.u(0,a6.bo(c4,b1+A.h(c5,f3,f4)))
c4=b4.h(0,f6)
c5=A.h(f6,f1,f2)
c2.u(0,d8.dc(c4,b1+A.h(c5,f3,f4)))
B.a.j(a0,c2)}B.a.a6(a0,new A.f6())
c6=d8.dH(o.h(0,"events"),A.f(e0,"events"),h)
c7=new A.aL(a0)
c8=a6.bS(o.h(0,f7),A.f(e0,f7))
l=A.o(a4,a7)
k=h.a
l.i(0,"period.key",k)
l.i(0,"period.start",a8.p(0))
l.i(0,"period.end",a9.p(0))
a8=h.b
l.i(0,"period.type",a8)
l.i(0,"period.timezone",h.e)
l.i(0,"period.events",c6)
if(g)l.i(0,"period.groupLessons",c7)
else l.i(0,"period.lessons",c7)
g=a8==="calendar_month"
if(g)l.i(0,"month.key",k)
if(g&&i==="institution")l.i(0,"month.lessons",c7)
l.u(0,c8)
l.i(0,"group.id",o.h(0,e7)==null?d9:A.A(A.u(o.h(0,e7),A.f(e0,e7),"\u8ba1\u85aa\u7ec4"),"id",A.f(e0,e7),"\u8ba1\u85aa\u7ec4"))
l.u(0,a6.bg(e5,o.h(0,"fields"),A.f(e0,"fields")))
t=d8.bV(l)
l=d8.e
k=l==null
if(!k)l.en(h,a3,a2.length)
c9=A.e([],a)
if(f9.c.length!==0)for(i=a0.length,d0=0;d0<a0.length;a0.length===i||(0,A.i)(a0),++d0){d1=a0[d0]
s=A.e([],a1)
B.a.j(t.f,d1)
try{for(g=f9.c,a6=g.length,d2=0;d2<g.length;g.length===a6||(0,A.i)(g),++d2){r=g[d2]
t.R(r.a.a)
q=r.a.a.a7(t,"\u66ff\u4ee3\u58f0\u660e\u7684 when \u6761\u4ef6")
if(!k)l.bf(r.a.a.a,q)
if(q)for(a8=r.b,b1=a8.length,d3=0;d3<a8.length;a8.length===b1||(0,A.i)(a8),++d3){p=a8[d3]
if(!J.kx(s,p))J.b0(s,p)}}}finally{g=t.f
if(0>=g.length)return A.b(g,-1)
g.pop()}if(J.c8(s)!==0)B.a.j(c9,A.j(["lessonId",d1.h(0,"lesson.id"),"lineIds",s],a4,a7))}d4=A.e([],u.g)
for(l=f9.b,k=l.length,d0=0;d0<l.length;l.length===k||(0,A.i)(l),++d0){d5=A.ii(l[d0],t)
if(d5!=null)B.a.j(d4,d5)}d6=A.jW(d4)
l=n.c
d7=l==null?d9:A.ag(a9.gE()+l).p(0)
l=A.e([],a)
for(k=u.W.a(d6.h(0,f6)),i=k.length,g=u.f,d0=0;d0<k.length;k.length===i||(0,A.i)(k),++d0){a=g.a(k[d0])
a1=A.aT(a4,a7)
a1.u(0,a)
if(J.H(a.h(0,"settlement"),"lock_on_period_end"))a1.i(0,"lockOnOrAfter",d7)
l.push(a1)}d6.i(0,f6,l)
l=A.o(a4,a7)
l.i(0,e5,h.aj())
l.i(0,"lessonCount",a0.length)
l.i(0,"excludedLessonIds",a2)
l.i(0,"replaced",c9)
l.u(0,d6)
return d8.b3(A.h4(o,f8.e,d8.gbh(),e5),l)},
dc(a,b){var t,s,r,q
if(a==null)return B.e
t=A.o(u.N,u.X)
for(s=A.u(a,b,"\u5355\u8282\u660e\u7ec6").gL(),s=s.gv(s);s.m();){r=s.gq()
q=r.b
if(!(q instanceof A.k))throw A.a(A.d("E_INPUT","\u5355\u8282\u660e\u7ec6\u91d1\u989d\u5fc5\u987b\u662f\u6570\u5b57",A.f(b,r.a),null))
t.i(0,"lines."+r.a,q)}return t},
dH(a,b,c){var t,s,r,q,p,o,n,m,l,k,j,i,h,g,f="\u4e1a\u52a1\u4e8b\u4ef6"
if(a==null)return B.cR
t=A.X(a,b,"events")
s=A.e([],u.d)
for(r=u.N,q=u.X,p=c.c,o=b+"/",n=c.d,m=0;m<t.length;++m){l=A.h(""+m,"~","~0")
k=o+A.h(l,"/","~1")
if(!(m<t.length))return A.b(t,m)
j=A.u(t[m],k,f)
A.D(j,B.E,k,f)
l=A.A(j,"date",k,f)
i=A.h("date","~","~0")
h=A.h(i,"/","~1")
g=A.ap(l)
if(g==null)A.K(A.d("E_DATE","\u65e5\u671f\u300c"+l+"\u300d\u4e0d\u662f\u6709\u6548\u7684 YYYY-MM-DD \u65e5\u671f",k+"/"+h,null))
if(!(B.b.n(g.gE(),p.gE())>=0&&B.b.n(g.gE(),n.gE())<0))continue
B.a.j(s,A.j(["id",A.A(j,"id",k,f),"type",A.A(j,"type",k,f),"date",g.p(0),"studentId",A.F(j,"studentId",k,f),"obligationId",A.F(j,"obligationId",k,f),"units",A.bA(j,"units",k,f)],r,q))}B.a.a6(s,new A.f2())
return new A.aL(s)},
aL(a){var t=this,s=u.d,r=new A.eJ(t,A.o(u.N,u.T),A.e([],s),A.e([],s)).ep(a)
return t.b3(A.h4(a,t.a.e,t.gbh(),"obligations"),r)},
bj(a){var t,s,r,q,p="/input",o="\u671f\u95f4\u8f93\u5165",n=this.a.ay
if(n==null)throw A.a(A.d("E_NO_STAGE","\u89c4\u5219\u5305\u6ca1\u6709 periodDefinition","/periodDefinition",null))
t=A.u(a,p,o)
A.D(t,B.dJ,p,o)
s=A.F(t,"key",p,o)
r=n.cP(A.F(t,"date",p,o),s,p,A.A(t,"timezone",p,o))
s=A.bK(r.aj(),u.N,u.X)
q=n.c
if(q!=null)s.i(0,"lockOnOrAfter",A.ag(r.d.gE()+q).p(0))
return s}}
A.f5.prototype={
$1(a){var t=this.b,s=A.bA(this.a,a,t,"\u5b66\u751f")
if(s!=null&&s.a.a)throw A.a(A.d("E_INPUT",a+" \u4e0d\u80fd\u4e3a\u8d1f\u6570",A.f(t,a),null))
return s},
$S:44}
A.f3.prototype={
$0(){var t=this
return t.a.c1(t.b,t.c,t.d)},
$S:7}
A.f4.prototype={
$0(){return this.a.c1(this.b,this.c,"regular")},
$S:7}
A.f7.prototype={
$2(a,b){var t=u.af
return t.a(a).f.n(0,t.a(b).f)},
$S:53}
A.f1.prototype={
$1(a){var t,s,r=this.a,q=r.h(0,a)==null?B.e:A.u(r.h(0,a),A.f(this.b,a),a),p=A.o(u.N,u.G)
for(r=q.gL(),r=r.gv(r);r.m();){t=r.gq()
s=t.b
if(!(s instanceof A.k)||s.a.a)throw A.a(A.d("E_INPUT","\u8d77\u59cb\u7d2f\u8ba1\u8bfe\u65f6\u5fc5\u987b\u662f\u975e\u8d1f\u6570\u5b57",A.f(A.f(this.b,a),t.a),null))
p.i(0,t.a,s)}return p},
$S:54}
A.f6.prototype={
$2(a,b){var t="lesson.id",s=u.f
s.a(a)
s.a(b)
return B.c.n(A.w(a.h(0,t)),A.w(b.h(0,t)))},
$S:8}
A.f2.prototype={
$2(a,b){var t=u.f
t.a(a)
t.a(b)
return B.c.n(A.w(a.h(0,"id")),A.w(b.h(0,"id")))},
$S:8}
A.be.prototype={}
A.dZ.prototype={}
A.bU.prototype={
ak(a){var t,s,r,q,p,o,n,m,l,k=this,j="E_VAR_NOT_AVAILABLE"
for(t=a.a,s=t.length,r=k.b,q=k.c,p=!k.d,o=0;o<t.length;t.length===s||(0,A.i)(t),++o){n=t[o]
m=n.a
if(B.a4.t(0,m)){if(p)throw A.a(A.d("E_RECURSION",m+" \u53ea\u80fd\u5728\u9e3d\u5b50\u8bfe\uff08noShow\uff09\u5206\u652f\u4e2d\u4f7f\u7528\uff1b"+k.a+"\u8bfb\u53d6\u5b83\u4f1a\u5f62\u6210\u9012\u5f52\u6216\u65e0\u610f\u4e49\u7684\u5f15\u7528",n.b,n.c))
continue}if(B.c.X(m,"field.")){m=m.split(".")
if(1>=m.length)return A.b(m,1)
l=m[1]
if(!q.t(0,l))throw A.a(A.d(j,k.a+"\u4e0d\u80fd\u8bfb\u53d6 "+l+" \u4e0a\u7684\u81ea\u5b9a\u4e49\u5b57\u6bb5\uff08\u53ef\u7528\uff1a"+q.A(0,"\u3001")+"\uff09",n.b,n.c))
continue}if(!r.t(0,m))throw A.a(A.d(j,"\u300c"+m+"\u300d\u4e0d\u80fd\u5728"+k.a+"\u4e2d\u4f7f\u7528",n.b,n.c))}t=a.b
if(0<t.length){n=t[0]
throw A.a(A.d("E_SCOPE","item."+n.a+" \u53ea\u80fd\u5728\u96c6\u5408\u6c47\u603b\u7684\u6761\u4ef6\u6216\u53d6\u503c\u4e2d\u4f7f\u7528",n.b,n.c))}}}
A.bb.prototype={}
A.dO.prototype={}
A.b2.prototype={}
A.e0.prototype={}
A.bg.prototype={}
A.ej.prototype={
ged(){var t,s,r=A.o(u.N,u.U)
for(t=this.r,t=new A.a7(t,A.v(t).k("a7<1,2>")).gv(0);t.m();){s=t.d
r.i(0,s.a,s.b.a)}return r},
cG(a,b,c){var t=u.c,s=new A.dO(A.e([],t),A.e([],t)),r=this.am(a,b,new A.bg(s,c==null?B.p:A.e([c],u.s),B.p))
this.c4(r,b)
return new A.b2(r,s)},
ao(a,b){return this.cG(a,b,null)},
ec(){var t,s,r
for(t=this.c.gM(),t=t.gv(t);t.m();){s=t.gq()
r=A.h(s,"~","~0")
this.c8(s,"/definitions/"+A.h(r,"/","~1"))}},
c4(a,b){var t=a.d,s=this.d.c
if(t>s)throw A.a(A.d("E_LIMIT_DEPTH","\u8868\u8fbe\u5f0f\u5d4c\u5957 "+t+" \u5c42\uff08\u542b ref \u5c55\u5f00\uff09\uff0c\u8d85\u8fc7\u4e0a\u9650 "+s+" \u5c42",b,null))},
aZ(a){var t=this.d.b
if(++this.e>t)throw A.a(A.d("E_LIMIT_NODES","\u8868\u8fbe\u5f0f\u8282\u70b9\u8d85\u8fc7\u4e0a\u9650 "+t+" \u4e2a",a,null))},
c8(a,b){var t,s,r,q,p,o,n=this,m=n.r,l=m.h(0,a)
if(l!=null)return l
q=n.c
if(!q.C(a))throw A.a(A.d("E_UNKNOWN_REF","definitions \u4e2d\u6ca1\u6709\u300c"+a+"\u300d",b,null))
p=n.w
if(B.a.t(p,a)){m=A.E(B.a.cY(p,B.a.aJ(p,a)),u.N)
m.push(a)
throw A.a(A.d("E_CYCLE","definitions \u5b58\u5728\u5faa\u73af\u5f15\u7528\uff1a"+B.a.A(m," \u2192 "),b,null))}B.a.j(p,a)
try{t=A.f("/definitions",a)
o=u.c
s=new A.dO(A.e([],o),A.e([],o))
r=n.am(q.h(0,a),t,new A.bg(s,B.p,B.p))
n.c4(r,t)
q=new A.e0(r,s)
m.i(0,a,q)
return q}finally{if(0>=p.length)return A.b(p,-1)
p.pop()}},
P(a,b,c){return A.d(a,b,c,null)},
am(b4,b5,b6){var t,s,r,q,p,o,n,m,l,k,j,i,h,g,f,e,d,c,b,a,a0,a1,a2,a3,a4,a5,a6=this,a7="E_SYNTAX",a8="E_UNKNOWN_OP",a9="\u300d\uff1b\u53ea\u80fd\u4f7f\u7528\u89c4\u5219\u8bed\u8a00\u767d\u540d\u5355\u4e2d\u7684\u79ef\u6728",b0="E_UNKNOWN_PARAM",b1="\u81f3\u5c11 2 \u4e2a\u53c2\u6570",b2="1 \u4e2a\u53c2\u6570",b3="excess_only"
a6.aZ(b5)
if(b4 instanceof A.k||typeof b4=="string"||A.a5(b4))return A.l1(b5,b4)
if(b4==null)throw A.a(a6.P(a7,"\u8868\u8fbe\u5f0f\u4e2d\u4e0d\u80fd\u76f4\u63a5\u5199 null\uff1b\u7a7a\u503c\u53ea\u80fd\u6765\u81ea\u6846\u67b6\u6570\u636e\uff0c\u5e76\u7528 is_empty \u5224\u65ad",b5))
t=u.j
if(t.b(b4))throw A.a(a6.P(a7,"\u6570\u7ec4\u4e0d\u80fd\u5355\u72ec\u4f5c\u4e3a\u8868\u8fbe\u5f0f\uff0c\u53ea\u80fd\u4f5c\u4e3a\u8fd0\u7b97\u7684\u53c2\u6570\u5217\u8868\u6216\u6863\u4f4d\u8868",b5))
u.f.a(b4)
if(b4.gD(b4)!==1)throw A.a(a6.P(a7,"\u6bcf\u4e2a\u8fd0\u7b97\u5bf9\u8c61\u5fc5\u987b\u6070\u597d\u6709\u4e00\u4e2a\u952e\uff08\u8fd0\u7b97\u540d\uff09\uff0c\u5b9e\u9645\u6709 "+b4.gD(b4)+" \u4e2a",b5))
s=b4.gM().gaz(0)
r=A.f(b5,s)
if(!B.dS.t(0,s))throw A.a(a6.P(a8,"\u4e0d\u652f\u6301\u7684\u8fd0\u7b97\u300c"+s+a9,r))
q=b4.h(0,s)
p=t.b(q)?q:[q]
o=new A.eo(q,r)
n=new A.eq(a6,p,o,b6)
m=new A.ep(a6,s,p,r)
switch(s){case"var":t=p.length
if(t===1){if(0>=t)return A.b(p,0)
t=typeof p[0]=="string"}else t=!1
m.$2(t,"1 \u4e2a\u6587\u672c\u53c2\u6570\uff08\u6570\u636e\u8def\u5f84\uff09")
if(0>=p.length)return A.b(p,0)
return a6.d9(A.w(p[0]),b5,b6)
case"param":t=p.length
if(t===1){if(0>=t)return A.b(p,0)
t=typeof p[0]=="string"}else t=!1
m.$2(t,"1 \u4e2a\u6587\u672c\u53c2\u6570\uff08\u53c2\u6570\u952e\uff09")
if(0>=p.length)return A.b(p,0)
l=A.w(p[0])
if(!a6.a.C(l))throw A.a(a6.P(b0,"\u89c4\u5219\u5305\u6ca1\u6709\u58f0\u660e\u53c2\u6570\u300c"+l+"\u300d",b5))
return A.l9(b5,l)
case"field":t=p.length
if(t===1){if(0>=t)return A.b(p,0)
t=typeof p[0]=="string"}else t=!1
m.$2(t,"1 \u4e2a\u6587\u672c\u53c2\u6570\uff08\u5b57\u6bb5\u8def\u5f84\uff09")
if(0>=p.length)return A.b(p,0)
return a6.dj(A.w(p[0]),b5,b6)
case"ref":t=p.length
if(t===1){if(0>=t)return A.b(p,0)
t=typeof p[0]=="string"}else t=!1
m.$2(t,"1 \u4e2a\u6587\u672c\u53c2\u6570\uff08\u5b9a\u4e49\u540d\uff09")
if(0>=p.length)return A.b(p,0)
return a6.dO(A.w(p[0]),b5,b6)
case"+":case"*":m.$2(p.length>=2,b1)
t=A.e([],u.I)
for(k=0;k<p.length;++k)t.push(n.$1(k))
return A.eh(b5,s,t)
case"-":t=p.length
m.$2(t===1||t===2,"1 \u4e2a\uff08\u53d6\u8d1f\uff09\u6216 2 \u4e2a\u53c2\u6570")
t=A.e([],u.I)
for(k=0;k<p.length;++k)t.push(n.$1(k))
return A.eh(b5,s,t)
case"/":m.$2(p.length===2,"2 \u4e2a\u53c2\u6570")
return A.eh(b5,s,A.e([n.$1(0),n.$1(1)],u.I))
case"min":case"max":m.$2(J.kz(p),"\u81f3\u5c11 1 \u4e2a\u53c2\u6570")
t=A.e([],u.I)
for(k=0;k<p.length;++k)t.push(n.$1(k))
return A.eh(b5,s,t)
case"round_money":m.$2(p.length===1,b2)
return A.ld(b5,n.$1(0))
case"==":case"!=":case">":case">=":case"<":case"<=":m.$2(p.length===2,"2 \u4e2a\u53c2\u6570")
return A.kM(b5,s,n.$1(0),n.$1(1))
case"and":case"or":m.$2(p.length>=2,b1)
t=A.e([],u.I)
for(k=0;k<p.length;++k)t.push(n.$1(k))
return A.l2(b5,s,t)
case"not":m.$2(p.length===1,b2)
return A.l7(b5,n.$1(0))
case"is_empty":m.$2(p.length===1,b2)
return A.kU(b5,n.$1(0))
case"if":t=p.length
m.$2(t>=3&&(t&1)===1,"\u5947\u6570\u4e2a\u53c2\u6570\uff08\u6761\u4ef6\u3001\u7ed3\u679c\u2026\u2026\u3001\u5426\u5219\uff09\uff0c\u81f3\u5c11 3 \u4e2a")
t=u.I
j=A.e([],t)
i=A.e([],t)
for(k=0;t=k+1,h=p.length,t<h;k+=2){B.a.j(j,n.$1(k))
B.a.j(i,n.$1(t))}return A.kT(b5,j,i,n.$1(h-1))
case"case":m.$2(p.length>=3,"\u5339\u914d\u5bf9\u8c61\u52a0\u81f3\u5c11\u4e00\u7ec4\u300c\u5339\u914d\u503c, \u7ed3\u679c\u300d")
return a6.d7(p,b5,o,b6)
case"lookup":m.$2(p.length===3,"3 \u4e2a\u53c2\u6570\uff08\u5e74\u7ea7\u8868\u53c2\u6570\u540d\u3001\u5e74\u7ea7\u4ee3\u53f7\u3001\u5217\u540d\uff09")
u.E.a(o)
if(0>=p.length)return A.b(p,0)
g=p[0]
if(typeof g!="string")A.K(a6.P(a7,"lookup \u7684\u7b2c 1 \u4e2a\u53c2\u6570\u5fc5\u987b\u662f\u5e74\u7ea7\u8868\u53c2\u6570\u540d\uff08\u6587\u672c\uff09",o.$1(0)))
f=a6.a.h(0,g)
if(f==null)A.K(a6.P(b0,"\u89c4\u5219\u5305\u6ca1\u6709\u58f0\u660e\u53c2\u6570\u300c"+g+"\u300d",o.$1(0)))
if(f.c!=="grade_columns")A.K(a6.P("E_TYPE","\u53c2\u6570\u300c"+g+"\u300d\u4e0d\u662f grade_columns \u5e74\u7ea7\u8868\uff0c\u4e0d\u80fd\u7528\u4e8e lookup",o.$1(0)))
a6.aZ(o.$1(0))
if(2>=p.length)return A.b(p,2)
e=p[2]
if(typeof e=="string"&&!f.e.C(e))A.K(a6.P("E_UNKNOWN_COLUMN","\u5e74\u7ea7\u8868\u300c"+g+"\u300d\u6ca1\u6709\u5217\u300c"+e+"\u300d\uff1b\u5df2\u58f0\u660e\uff1a"+f.e.gM().A(0,"\u3001"),o.$1(2)))
if(1>=p.length)return A.b(p,1)
return A.l3(b5,g,a6.am(p[1],o.$1(1),b6),a6.am(e,o.$1(2),b6))
case"tier_pick":t=p.length
m.$2(t===2||t===3,"2 \u6216 3 \u4e2a\u53c2\u6570\uff08\u6570\u503c\u3001\u6863\u4f4d\u3001\u53d6\u503c\u5b57\u6bb5\uff09")
t=p.length
if(t===3){if(2>=t)return A.b(p,2)
d=p[2]
if(typeof d!="string")throw A.a(a6.P(a7,"tier_pick \u7684\u7b2c 3 \u4e2a\u53c2\u6570\u5fc5\u987b\u662f\u6587\u672c\uff08\u6863\u4f4d\u4e2d\u7684\u5b57\u6bb5\u540d\uff09",o.$1(2)))}else d="value"
t=n.$1(0)
if(1>=p.length)return A.b(p,1)
return A.ll(b5,t,a6.aY(p[1],o.$1(1),b6),d)
case"tiered":m.$2(p.length===3,"3 \u4e2a\u53c2\u6570\uff08\u6570\u503c\u3001\u6863\u4f4d\u3001\u65b9\u5f0f\uff09")
if(2>=p.length)return A.b(p,2)
c=p[2]
t=J.bz(c)
if(!t.N(c,b3)&&!t.N(c,"all"))throw A.a(a6.P(a7,"tiered \u7684\u65b9\u5f0f\u53ea\u80fd\u662f excess_only\uff08\u4ec5\u8d85\u51fa\u90e8\u5206\uff09\u6216 all\uff08\u5168\u90e8\u6570\u91cf\uff09",o.$1(2)))
h=n.$1(0)
if(1>=p.length)return A.b(p,1)
return A.lm(b5,h,a6.aY(p[1],o.$1(1),b6),t.N(c,b3))
case"segmented":m.$2(p.length===4,"4 \u4e2a\u53c2\u6570\uff08\u8d77\u70b9\u3001\u957f\u5ea6\u3001\u57fa\u7840\u5355\u4ef7\u3001\u6863\u4f4d\uff09")
t=n.$1(0)
h=n.$1(1)
b=n.$1(2)
if(3>=p.length)return A.b(p,3)
return A.lj(b5,t,h,b,a6.aY(p[3],o.$1(3),b6))
case"sum":m.$2(p.length===3,"3 \u4e2a\u53c2\u6570\uff08\u96c6\u5408\u3001\u6761\u4ef6\u3001\u53d6\u503c\uff09")
a=n.$1(0)
a0=a6.bE(b6,a,s,o.$1(0))
return A.lk(b5,a,n.$2(1,a0),n.$2(2,a0))
case"count":m.$2(p.length===2,"2 \u4e2a\u53c2\u6570\uff08\u96c6\u5408\u3001\u6761\u4ef6\uff09")
a=n.$1(0)
return A.kP(b5,a,n.$2(1,a6.bE(b6,a,s,o.$1(0))))
case"group_sum":m.$2(p.length===4,"4 \u4e2a\u53c2\u6570\uff08\u96c6\u5408\u3001\u5206\u7ec4\u952e\u3001\u6761\u4ef6\u3001\u53d6\u503c\uff09")
a=n.$1(0)
a0=a6.bE(b6,a,s,o.$1(0))
return A.kS(b5,a,n.$2(1,a0),n.$2(2,a0),n.$2(3,a0))
case"allocate":m.$2(p.length===4,"4 \u4e2a\u53c2\u6570\uff08\u5404\u7ec4\u6570\u91cf\u3001\u6392\u5e8f\u5355\u4ef7\u3001\u533a\u95f4\u8868\u3001\u533a\u95f4\u5355\u4ef7\uff09")
a1=n.$1(0)
if(a1.gab()!=="entries")throw A.a(a6.P("E_TYPE","allocate \u7684\u7b2c 1 \u4e2a\u53c2\u6570\u5fc5\u987b\u662f group_sum \u7684\u7ed3\u679c",o.$1(0)))
t=b6.a
h=b6.b
b=u.N
a2=A.E(h,b)
a2.push("groups")
a3=b6.c
a4=n.$2(1,new A.bg(t,a2,a3))
if(2>=p.length)return A.b(p,2)
a5=a6.aY(p[2],o.$1(2),b6)
h=A.E(h,b)
h.push("pieceRate")
return A.kD(b5,a1,a4,a5,n.$2(3,new A.bg(t,h,a3)))}throw A.a(a6.P(a8,"\u4e0d\u652f\u6301\u7684\u8fd0\u7b97\u300c"+s+a9,r))},
bE(a,b,c,d){var t,s=b.gab()
if(s==null)throw A.a(this.P("E_TYPE",c+" \u7684\u7b2c 1 \u4e2a\u53c2\u6570\u5fc5\u987b\u662f\u96c6\u5408\uff08period.lessons\u3001period.groupLessons\u3001period.events\u3001group_sum \u6216 allocate \u7684\u7ed3\u679c\uff09",d))
t=A.E(a.b,u.N)
t.push(s)
return new A.bg(a.a,t,a.c)},
d9(a,b,c){var t
if(B.c.X(a,"item.")){t=B.c.V(a,5)
this.cz(t,b,c)
return A.fd(b,t,!0,null)}if(!$.kn().t(0,a))throw A.a(this.P("E_UNKNOWN_VAR","\u6ca1\u6709\u540d\u4e3a\u300c"+a+"\u300d\u7684\u6846\u67b6\u6570\u636e\uff1b\u8bf7\u67e5\u770b\u5b98\u65b9\u6570\u636e\u6e05\u5355",b))
B.a.j(c.a.a,new A.bb(a,b,c.c))
return A.fd(b,a,!1,B.b_.h(0,a))},
dj(a,b,c){var t,s=this,r="E_UNKNOWN_FIELD",q=B.c.X(a,"item."),p=q?B.c.V(a,5):a,o=B.c.aJ(p,"."),n=o<0,m=n?p:B.c.a8(p,0,o),l=n?"":B.c.V(p,o+1)
if(!B.G.t(0,m)||l.length===0)throw A.a(s.P(r,"\u5b57\u6bb5\u8def\u5f84\u300c"+a+"\u300d\u5e94\u5199\u6210 <owner>.<\u5b57\u6bb5key>\uff0cowner \u4e3a student\u3001lesson\u3001institution \u6216 period",b))
if(!s.b.C(m+"."+l))throw A.a(s.P(r,"\u89c4\u5219\u5305\u6ca1\u6709\u5728 customFields \u4e2d\u58f0\u660e "+m+" \u5b57\u6bb5\u300c"+l+"\u300d",b))
t="field."+m+"."+l
if(q){s.cz(t,b,c)
return A.fd(b,t,!0,null)}B.a.j(c.a.a,new A.bb(t,b,c.c))
return A.fd(b,t,!1,null)},
cz(a,b,c){var t=c.b
if(t.length===0){B.a.j(c.a.b,new A.bb(a,b,c.c))
return}this.c5(B.a.gbd(t),a,b,c.c)},
c5(a,b,c,d){var t,s,r
u.h.a(d)
t=new A.el(b,c,d)
switch(a){case"lessons":if(B.a3.t(0,b))return
if(B.c.X(b,"lines.")&&b.length>6){B.a.j(this.f,new A.bb(B.c.V(b,6),c,d))
return}if(B.c.X(b,"field.student.")||B.c.X(b,"field.lesson."))return
throw A.a(t.$1(B.a3.cK(0,new A.em(),u.N).A(0,"\u3001")+"\u3001item.lines.<lineId>"))
case"events":if(B.E.t(0,b))return
throw A.a(t.$1(B.E.cK(0,new A.en(),u.N).A(0,"\u3001")))
case"entries":case"groups":if(b==="key"||b==="value")return
throw A.a(t.$1("item.key\u3001item.value"))
case"pieces":case"pieceRate":if(B.cT.t(0,b)||B.c.X(b,"band."))return
s=a==="pieces"
if(s)r=b==="rate"||b==="amount"
else r=!1
if(r)return
throw A.a(t.$1(s?"item.key\u3001item.quantity\u3001item.from\u3001item.to\u3001item.rate\u3001item.amount\u3001item.band.*":"item.key\u3001item.quantity\u3001item.from\u3001item.to\u3001item.band.*"))}},
dO(a,b,c){var t,s,r,q,p,o,n,m,l,k,j=this.c8(a,b),i=u.N,h=A.E(c.c,i)
h.push(b)
for(t=j.b,s=t.a,r=s.length,q=c.a,p=q.a,o=0;o<s.length;s.length===r||(0,A.i)(s),++o){n=s[o]
m=A.E(h,i)
B.a.u(m,n.c)
B.a.j(p,new A.bb(n.a,n.b,m))}for(t=t.b,s=t.length,r=c.b,q=q.b,o=0;o<t.length;t.length===s||(0,A.i)(t),++o){n=t[o]
p=n.a
m=n.b
if(r.length===0){l=A.E(h,i)
B.a.u(l,n.c)
B.a.j(q,new A.bb(p,m,l))}else{l=B.a.gbd(r)
k=A.E(h,i)
B.a.u(k,n.c)
this.c5(l,p,m,k)}}return A.lb(b,a,j.a)},
d7(a,b,c,d){var t,s,r,q,p,o,n,m,l,k,j=this,i="E_SYNTAX"
u.E.a(c)
if(0>=a.length)return A.b(a,0)
t=j.am(a[0],c.$1(0),d)
s=a.length-1
r=B.b.I(s,2)
q=A.e([],u.H)
p=A.e([],u.I)
for(o=0;o<r;++o){n=o*2
m=1+n
if(!(m<a.length))return A.b(a,m)
l=a[m]
if(typeof l!="string"&&!(l instanceof A.k)&&!A.a5(l))throw A.a(j.P(i,"case \u7684\u5339\u914d\u503c\u5fc5\u987b\u662f\u6587\u672c\u3001\u6570\u5b57\u6216\u5e03\u5c14\u5b57\u9762\u91cf",c.$1(m)))
if(B.a.aa(q,new A.ek(l)))throw A.a(j.P(i,"case \u7684\u5339\u914d\u503c\u91cd\u590d",c.$1(m)))
j.aZ(c.$1(m))
l.toString
B.a.j(q,l)
n=2+n
if(!(n<a.length))return A.b(a,n)
B.a.j(p,j.am(a[n],c.$1(n),d))}if((s&1)===1){n=a.length
m=n-1
if(!(m>=0))return A.b(a,m)
k=j.am(a[m],c.$1(m),d)}else k=null
return A.kG(b,t,q,p,k)},
aY(a,b,c){var t,s=this
if(u.j.b(a)){s.aZ(b)
return A.ln(b,A.jN(a,b,s.d,null,"\u6863\u4f4d"))}t=s.am(a,b,c)
if(t instanceof A.aB&&s.a.h(0,t.e).c!=="tiers")throw A.a(s.P("E_TYPE","\u53c2\u6570\u300c"+t.e+"\u300d\u4e0d\u662f\u6863\u4f4d\u8868\uff08tiers\uff09",b))
return t}}
A.eo.prototype={
$1(a){var t=this.b
return u.j.b(this.a)?A.f(t,a):t},
$S:64}
A.eq.prototype={
$2(a,b){var t,s,r=this,q=r.b
if(!(a>=0&&a<q.length))return A.b(q,a)
q=q[a]
t=r.c.$1(a)
s=b==null?r.d:b
return r.a.am(q,t,s)},
$1(a){return this.$2(a,null)},
$S:67}
A.ep.prototype={
$2(a,b){var t=this
if(!a)throw A.a(t.a.P("E_ARITY","\u300c"+t.b+"\u300d\u9700\u8981"+b+"\uff0c\u5b9e\u9645\u6709 "+t.c.length+" \u4e2a\u53c2\u6570",t.d))},
$S:15}
A.el.prototype={
$1(a){return A.d("E_UNKNOWN_VAR","\u96c6\u5408\u9879\u6ca1\u6709\u5b57\u6bb5\u300citem."+this.a+"\u300d\uff1b\u6b64\u5904\u53ef\u7528\uff1a"+a,this.b,this.c)},
$S:9}
A.em.prototype={
$1(a){return"item."+A.w(a)},
$S:1}
A.en.prototype={
$1(a){return"item."+A.w(a)},
$S:1}
A.ek.prototype={
$1(a){var t,s=this
A.h_(a)
t=!0
if(!(typeof a=="string"&&typeof s.a=="string"))if(!(a instanceof A.k&&s.a instanceof A.k))t=A.a5(a)&&A.a5(s.a)
return t&&J.H(a,s.a)},
$S:18}
A.ac.prototype={}
A.ha.prototype={
$5(a,b,c,d,e){var t,s=this.a.b.h(0,b)
if(s==null)s=B.dw
t=A.e([],u.s)
if(!s.t(0,!0))t.push(d)
if(!s.t(0,!1))t.push(e)
B.a.j(this.b,new A.ac(a,b,c,t))},
$S:19}
A.hb.prototype={
$1(a){var t,s,r,q,p,o,n=this,m=a.a
if(!n.a.j(0,a.b+"@"+m))return
A:{if(a instanceof A.cg){t=n.b.a.h(0,m)
if(t==null)t=B.a9
s=A.e([],u.s)
for(r=a.e,q=0;q<=r.length;++q)if(!t.t(0,q))s.push(q<r.length?"\u7b2c "+(q+1)+" \u4e2a\u6761\u4ef6\u6210\u7acb":"\u6240\u6709\u6761\u4ef6\u90fd\u4e0d\u6210\u7acb\uff08\u5426\u5219\u5206\u652f\uff09")
B.a.j(n.c,new A.ac("branch",m,"\u6761\u4ef6\u5206\u652f\uff08if\uff09",s))
break A}if(a instanceof A.ca){t=n.b.a.h(0,m)
if(t==null)t=B.a9
s=A.e([],u.s)
for(r=a.f,q=0;p=r.length,q<p;++q)if(!t.t(0,q)){if(!(q<r.length))return A.b(r,q)
p=r[q]
if(typeof p=="string")p="\u300c"+p+"\u300d"
else p=p instanceof A.k?p.B():A.l(p)
s.push("\u5339\u914d "+p)}if(a.w!=null&&!t.t(0,p))s.push("\u9ed8\u8ba4\u5206\u652f\uff08\u90fd\u4e0d\u5339\u914d\uff09")
B.a.j(n.c,new A.ac("case",m,"\u6309\u503c\u5339\u914d\uff08case\uff09",s))
break A}if(a instanceof A.bG){n.d.$5("empty",m,"\u7a7a\u503c\u5224\u65ad\uff08is_empty\uff09","\u503c\u4e3a\u7a7a","\u503c\u4e0d\u4e3a\u7a7a")
break A}if(a instanceof A.bS||a instanceof A.bu||a instanceof A.bR||a instanceof A.bn){B.a.j(n.c,A.mw(a,n.e,n.b))
break A}break A}if(a instanceof A.ba)return
for(m=a.c,s=m.length,o=0;o<m.length;m.length===s||(0,A.i)(m),++o)n.$1(m[o])},
$S:20}
A.hc.prototype={
$1(a){var t,s,r,q,p
for(t=a.gaQ(),s=t.length,r=this.a,q=0;q<t.length;t.length===s||(0,A.i)(t),++q)r.$1(t[q].a)
p=a.r
if(p!=null)this.b.$5("when",p.a.a,"\u660e\u7ec6\u300c"+a.c+"\u300d\u7684\u8f93\u51fa\u6761\u4ef6\uff08when\uff09","\u6761\u4ef6\u6210\u7acb\uff08\u8f93\u51fa\u8be5\u660e\u7ec6\uff09","\u6761\u4ef6\u4e0d\u6210\u7acb\uff08\u4e0d\u8f93\u51fa\u8be5\u660e\u7ec6\uff09")},
$S:21}
A.h3.prototype={
$1(a){u.U.a(a)
return a instanceof A.ar&&!a.f&&B.I.t(0,a.e)||B.a.aa(a.c,this)},
$S:22}
A.h2.prototype={
$1(a){return this.a.$1(u.n.a(a).a)},
$S:14}
A.es.prototype={
b6(a,b){var t=this.a,s=t.h(0,a)
if(s==null){s=A.a_(u.S)
t.i(0,a,s)
t=s}else t=s
return t.j(0,b)},
bf(a,b){var t=this.b,s=t.h(0,a)
if(s==null){s=A.a_(u.y)
t.i(0,a,s)
t=s}else t=s
return t.j(0,b)},
bm(a,b,a0){var t,s,r,q,p,o,n,m,l,k,j,i,h,g,f,e,d=this.c,c=d.h(0,a)
if(c==null){c=A.o(u.N,u.C)
d.i(0,a,c)}d=this.d
t=d.h(0,a)
if(t==null){t=A.o(u.N,u.G)
d.i(0,a,t)}for(d=a0.a,s=d.length,r=b.a,q=b.b,p=u.N,o=u._,n=0;n<d.length;d.length===s||(0,A.i)(d),++n){m=d[n]
l=A.e([m.b],o)
k=m.c
if(k!=null)l.push(k)
k=l.length
j=0
for(;j<l.length;l.length===k||(0,A.i)(l),++j){i=l[j]
h=i.B()
g=r.l(0,i.b).n(0,i.a.l(0,q))
f=c.h(0,h)
if(f==null){f=A.a_(p)
c.i(0,h,f)}if(g<0)e="below"
else e=g===0?"equal":"above"
f.j(0,e)
t.i(0,h,i)}}},
en(a,b,c){u.dh.a(b);++this.f
if(B.a.aa(b,new A.et(a,A.ag(a.d.gE()+-1))))this.r=!0
if(c>0)this.w=!0},
bW(a,b){var t=this.y,s=t.h(0,a)
if(s==null){s=A.a_(u.N)
t.i(0,a,s)
t=s}else t=s
return t.j(0,b)}}
A.et.prototype={
$1(a){u.l.a(a)
return a.N(0,this.a.c)||a.N(0,this.b)},
$S:24}
A.a8.prototype={
gE(){var t,s,r=this.b,q=this.a
if(r<=2)--q
t=B.b.I(q>=0?q:q-399,400)
s=q-t*400
r=B.b.I(153*B.b.U(r+9,12)+2,5)
return t*146097+(s*365+B.b.I(s,4)-B.b.I(s,100)+(r+this.c-1))-719468},
cD(a){var t=this.a*12+(this.b-1)+a,s=B.b.I(t,12),r=B.b.U(t,12)+1,q=this.c
return new A.a8(s,r,q<=A.eE(s,r)?q:A.eE(s,r))},
gcJ(){return B.b.U(this.gE()+3,7)+1},
n(a,b){u.l.a(b)
return B.b.n(this.gE(),b.gE())},
N(a,b){if(b==null)return!1
return b instanceof A.a8&&b.a===this.a&&b.b===this.b&&b.c===this.c},
gS(a){return A.eI(this.a,this.b,this.c,B.o)},
p(a){return B.c.ac(B.b.p(this.a),4,"0")+"-"+B.c.ac(B.b.p(this.b),2,"0")+"-"+B.c.ac(B.b.p(this.c),2,"0")},
$ia3:1}
A.cq.prototype={
n(a,b){var t
u.cP.a(b)
t=B.b.n(this.a,b.a)
return t!==0?t:B.b.n(this.b,b.b)},
$ia3:1}
A.bO.prototype={
n(a,b){var t,s
u.co.a(b)
t=this.a.n(0,b.a)
if(t!==0)return t
s=B.b.n(this.b,b.b)
if(s!==0)return s
return B.c.n(this.c,b.c)},
$ia3:1}
A.I.prototype={
gaf(){var t=this,s="\u89c4\u5219\u5305\u9519\u8bef\uff08"+t.a+"\uff09",r=t.c
if(r.length!==0)s+="\uff0c\u4f4d\u7f6e "+r
r=t.d
if(r.length!==0)s+="\uff08\u7ecf\u7531 "+B.a.A(r," \u2192 ")+" \u5f15\u7528\uff09"
s+="\uff1a"+t.b
return s.charCodeAt(0)==0?s:s},
aj(){var t=this
return A.j(["code",t.a,"message",t.b,"path",t.c,"via",t.d,"aiText",t.gaf()],u.N,u.X)},
p(a){return this.gaf()}}
A.dw.prototype={}
A.hi.prototype={
$1(a){return A.di(this.a.h(0,a))},
$S:1}
A.hg.prototype={
$1(a){var t,s,r,q,p,o,n,m=a.b,l=A.v(m).k("O<1>"),k=A.E(new A.O(m,l),l.k("p.E"))
l=A.e([],u.s)
for(t=this.a,s=t.length,r=0;r<t.length;t.length===s||(0,A.i)(t),++r){q=t[r]
if(m.C(q))l.push(q)}t=A.J(k)
s=t.k("V<1>")
p=A.E(new A.V(k,t.k("z(1)").a(new A.hh(this.b)),s),s.k("p.E"))
B.a.W(p)
t=A.e([],u.a_)
l=A.E(l,u.N)
B.a.u(l,p)
s=l.length
o=u.er
r=0
for(;r<l.length;l.length===s||(0,A.i)(l),++r){q=l[r]
n=m.h(0,q)
n.toString
t.push(new A.M(q,n,o))}return t},
$S:25}
A.hh.prototype={
$1(a){return!this.a.C(A.w(a))},
$S:26}
A.he.prototype={
$2(a,b){u.L.a(b)
return A.n4(a,$.iv(),u.ey.a(u.f6.a(new A.hf(b,this.a))),null)},
$S:27}
A.hf.prototype={
$1(a){var t=a.bq(1)
t.toString
t=this.a.h(0,t)
if(t==null){t=a.bq(1)
t.toString
t=this.b.$1(t)}return t},
$S:28}
A.dv.prototype={
R(a){var t=this.c
if(++this.e>t)throw A.a(this.F(a,"E_STEP_BUDGET","\u8ba1\u7b97\u6b65\u6570\u8d85\u8fc7\u4e0a\u9650 "+t+"\uff08\u542b\u96c6\u5408\u904d\u5386\uff09\uff0c\u5df2\u4e2d\u6b62\u3002\u8bf7\u51cf\u5c11\u96c6\u5408\u6c47\u603b\u7684\u5d4c\u5957\u6216\u6570\u636e\u91cf"))},
F(a,b,c){var t=A.E(this.r,u.N)
return A.d(b,c,a.a,t)},
saT(a){this.a=u.f.a(a)}}
A.B.prototype={
gab(){return null},
a5(a,b){var t,s=this
a.R(s)
t=s.G(a)
if(t==null)throw A.a(a.F(s,"E_NULL",b+"\u662f\u7a7a\u503c\uff0c\u7a7a\u503c\u4e0d\u7b49\u4e8e 0\uff1b\u8bf7\u5148\u7528 is_empty \u5224\u65ad"))
if(!(t instanceof A.k))throw A.a(a.F(s,"E_TYPE",b+"\u5e94\u4e3a\u6570\u503c\uff0c\u5b9e\u9645\u662f"+A.aH(t)))
return t},
a7(a,b){var t,s=this
a.R(s)
t=s.G(a)
if(t==null)throw A.a(a.F(s,"E_NULL",b+"\u662f\u7a7a\u503c\uff0c\u6761\u4ef6\u5fc5\u987b\u662f true \u6216 false"))
if(!A.a5(t))throw A.a(a.F(s,"E_TYPE",b+"\u5e94\u4e3a\u5e03\u5c14\u503c\uff0c\u5b9e\u9645\u662f"+A.aH(t)))
return t},
bk(a,b){var t,s=this
a.R(s)
t=s.G(a)
if(t==null)throw A.a(a.F(s,"E_NULL",b+"\u662f\u7a7a\u503c"))
if(typeof t!="string")throw A.a(a.F(s,"E_TYPE",b+"\u5e94\u4e3a\u6587\u672c\uff0c\u5b9e\u9645\u662f"+A.aH(t)))
return t},
bl(a,b){var t
a.R(this)
t=this.G(a)
if(!(t instanceof A.ae))throw A.a(a.F(this,"E_TYPE",b+"\u5e94\u4e3a\u6863\u4f4d\u8868\uff0c\u5b9e\u9645\u662f"+A.aH(t)))
return t}}
A.Y.prototype={
$2(a,b){var t
A.c1(a)
t=u.U.a(b).d
return t>a?t:a},
$S:29}
A.b8.prototype={
G(a){return this.e}}
A.ar.prototype={
gab(){return this.r},
G(a){var t,s,r,q,p=this
if(p.f){t=a.f
if(t.length===0)throw A.a(a.F(p,"E_SCOPE","item."+p.e+" \u53ea\u80fd\u5728\u96c6\u5408\u6c47\u603b\u7684\u6761\u4ef6\u6216\u53d6\u503c\u4e2d\u4f7f\u7528"))
return B.a.gbd(t).h(0,p.e)}t=p.e
s=a.w.cN(0,t)
if(s!=null){r=s.$0()
a.a.i(0,t,r)}q=a.a.h(0,t)
a.x.i(0,t,q)
return q}}
A.aB.prototype={
G(a){var t,s=this.e
a.y.j(0,s)
t=a.b
if(!t.C(s))throw A.a(a.F(this,"E_PARAM_MISSING","\u53c2\u6570\u300c"+s+"\u300d\u672a\u586b\u5199\uff0c\u4e5f\u6ca1\u6709\u9ed8\u8ba4\u503c"))
return t.h(0,s)}}
A.ba.prototype={
gab(){return this.f.gab()},
G(a){var t,s=a.r
B.a.j(s,this.a)
try{t=this.f
a.R(t)
t=t.G(a)
return t}finally{if(0>=s.length)return A.b(s,-1)
s.pop()}}}
A.bC.prototype={
G(a){var t,s,r,q,p,o,n,m,l,k=this,j=k.e
if(0>=j.length)return A.b(j,0)
t=k.b
s="\u300c"+t
r=j[0].a5(a,s+"\u300d\u7684\u7b2c 1 \u4e2a\u53c2\u6570")
if(t==="-"&&j.length===1)return A.h5(a,k,new A.k(r.a.J(0),r.b))
for(s+="\u300d\u7684\u7b2c ",q=r,p=1;p<j.length;p=o){o=p+1
n=j[p].a5(a,s+o+" \u4e2a\u53c2\u6570")
switch(t){case"+":m=n.b
l=q.b
q=A.r(q.a.l(0,m).H(0,n.a.l(0,l)),l.l(0,m))
break
case"-":m=n.b
l=q.b
q=A.r(q.a.l(0,m).a2(0,n.a.l(0,l)),l.l(0,m))
break
case"*":q=A.r(q.a.l(0,n.a),q.b.l(0,n.b))
break
case"/":m=n.a
l=m.n(0,$.Z())
if(l===0){if(!(p<j.length))return A.b(j,p)
throw A.a(a.F(j[p],"E_DIV_ZERO","\u9664\u6570\u4e3a 0\uff08\u5728\u300c/\u300d\u8fd0\u7b97\u4e2d\uff09\uff0c\u8bf7\u5148\u5224\u65ad\u9664\u6570\u662f\u5426\u4e3a 0"))}q=A.r(q.a.l(0,n.b),q.b.l(0,m))
break
case"min":q=q.a.l(0,n.b).n(0,n.a.l(0,q.b))<=0?q:n
break
case"max":q=q.a.l(0,n.b).n(0,n.a.l(0,q.b))>=0?q:n
break}m=q.a
m=m.a?new A.k(m.J(0),q.b):q
l=$.dl()
if(m.a.l(0,l.b).n(0,l.a.l(0,m.b))>=0||q.b.gan(0)>256)A.K(a.F(k,"E_OVERFLOW","\u8ba1\u7b97\u7ed3\u679c\u8d85\u51fa\u5141\u8bb8\u8303\u56f4\uff08\u7edd\u5bf9\u503c\u987b\u5c0f\u4e8e 10 \u7684 15 \u6b21\u65b9\u4e14\u7cbe\u5ea6\u6709\u9650\uff09"))}return A.h5(a,k,q)}}
A.cn.prototype={
G(a){return this.e.a5(a,"round_money \u7684\u53c2\u6570").ah(2)}}
A.cb.prototype={
G(a){var t,s,r,q,p,o,n,m=this,l=m.e
a.R(l)
t=l.G(a)
s=m.f
a.R(s)
r=s.G(a)
q=t==null
if(q||r==null){l=q?l:s
s=q?"\u5de6":"\u53f3"
throw A.a(a.F(l,"E_NULL","\u300c"+m.b+"\u300d\u6bd4\u8f83\u7684"+s+"\u8fb9\u662f\u7a7a\u503c\uff1b\u7a7a\u503c\u4e0d\u80fd\u76f4\u63a5\u6bd4\u8f83\uff0c\u8bf7\u5148\u7528 is_empty \u5224\u65ad"))}l=m.b
s=l==="=="
if(s||l==="!="){p=!0
if(!(t instanceof A.k&&r instanceof A.k))if(!(typeof t=="string"&&typeof r=="string")){q=A.a5(t)&&A.a5(r)
p=q}if(!p)throw A.a(a.F(m,"E_TYPE","\u300c"+l+"\u300d\u4e24\u8fb9\u7c7b\u578b\u4e0d\u540c\uff1a"+A.aH(t)+" \u4e0e "+A.aH(r)))
o=J.H(t,r)
return s?o:!o}if(t instanceof A.k&&r instanceof A.k)n=t.n(0,r)
else{s=!1
if(typeof t=="string")if(typeof r=="string"){q=$.kg().b
if(q.test(t))q=q.test(r)
else q=!1
if(!q){q=$.km().b
if(q.test(t))s=q.test(r)}else s=!0}if(s)n=B.c.n(t,r)
else throw A.a(a.F(m,"E_TYPE","\u300c"+l+"\u300d\u53ea\u80fd\u6bd4\u8f83\u4e24\u4e2a\u6570\u503c\u3001\u4e24\u4e2a\u65e5\u671f\u6216\u4e24\u4e2a\u65f6\u95f4\uff0c\u5b9e\u9645\u662f"+A.aH(t)+"\u4e0e"+A.aH(r)))}switch(l){case">":return n>0
case">=":return n>=0
case"<":return n<0
default:return n<=0}}}
A.cM.prototype={
G(a){var t,s,r,q,p,o=this.b,n=o==="and"
for(t=this.e,s=!n,o="\u300c"+o+"\u300d\u7684\u7b2c ",r=0;r<t.length;r=q){q=r+1
p=t[r].a7(a,o+q+" \u4e2a\u6761\u4ef6")
if(n&&!p)return!1
if(s&&p)return!0}return n}}
A.cS.prototype={
G(a){return!this.e.a7(a,"not \u7684\u53c2\u6570")}}
A.bG.prototype={
G(a){var t,s,r=this.e
a.R(r)
t=r.G(a)
s=!0
if(t!=null)if(!(typeof t=="string"&&t.length===0)){if(!(t instanceof A.aL&&t.b.length===0))r=t instanceof A.bJ&&t.a.length===0
else r=s
s=r}r=a.d
if(r!=null)r.bf(this.a,s)
return s}}
A.cg.prototype={
gab(){var t=this.f,s=A.J(t)
s=A.eD(new A.R(t,s.k("c?(1)").a(new A.ey()),s.k("R<1,c?>")),u.u)
s.j(0,this.r.gab())
return s.a===1?s.gaz(0):null},
G(a){var t,s,r,q,p=this
for(t=p.e,s=0;r=t.length,s<r;s=q){q=s+1
if(t[s].a7(a,"if \u7684\u7b2c "+q+" \u4e2a\u6761\u4ef6")){t=a.d
if(t!=null)t.b6(p.a,s)
t=p.f
if(!(s<t.length))return A.b(t,s)
t=t[s]
a.R(t)
return t.G(a)}}t=a.d
if(t!=null)t.b6(p.a,r)
t=p.r
a.R(t)
return t.G(a)}}
A.ey.prototype={
$1(a){return u.U.a(a).gab()},
$S:30}
A.ca.prototype={
G(a){var t,s,r,q,p,o,n,m,l,k=this,j=k.e
a.R(j)
t=j.G(a)
if(t==null)throw A.a(a.F(j,"E_NULL","case \u7684\u5339\u914d\u5bf9\u8c61\u662f\u7a7a\u503c\uff1b\u8bf7\u5148\u7528 is_empty \u5224\u65ad"))
for(j=k.f,s=typeof t=="string",r=t instanceof A.k,q=A.a5(t),p=0;o=j.length,p<o;++p){n=j[p]
m=!0
if(!(typeof n=="string"&&s))if(!(n instanceof A.k&&r)){o=A.a5(n)&&q
m=o}if(m&&J.H(n,t)){j=a.d
if(j!=null)j.b6(k.a,p)
j=k.r
if(!(p<j.length))return A.b(j,p)
j=j[p]
a.R(j)
return j.G(a)}}l=k.w
if(l==null)throw A.a(a.F(k,"E_NO_BRANCH","case \u6ca1\u6709\u4e0e "+A.mH(t)+" \u5339\u914d\u7684\u5206\u652f\uff0c\u4e5f\u6ca1\u6709\u9ed8\u8ba4\u5206\u652f"))
j=a.d
if(j!=null)j.b6(k.a,o)
a.R(l)
return l.G(a)}}
A.cN.prototype={
G(a){var t,s,r,q,p,o,n=this,m="E_LOOKUP_MISSING",l=n.e
a.y.j(0,l)
t=a.b
if(!t.C(l))throw A.a(a.F(n,"E_PARAM_MISSING","\u53c2\u6570\u300c"+l+"\u300d\u672a\u586b\u5199\uff0c\u4e5f\u6ca1\u6709\u9ed8\u8ba4\u503c"))
s=t.h(0,l)
if(!(s instanceof A.aA))throw A.a(a.F(n,"E_TYPE","\u53c2\u6570\u300c"+l+"\u300d\u4e0d\u662f\u5e74\u7ea7\u8868"))
r=n.f.bk(a,"lookup \u7684\u5e74\u7ea7\u4ee3\u53f7")
q=n.r.bk(a,"lookup \u7684\u5217\u540d")
p=s.b.h(0,r)
if(p==null)throw A.a(a.F(n,m,"\u5e74\u7ea7\u8868\u300c"+l+"\u300d\u4e2d\u6ca1\u6709\u5e74\u7ea7\u300c"+r+"\u300d"))
o=p.h(0,q)
if(o==null)throw A.a(a.F(n,m,"\u5e74\u7ea7\u8868\u300c"+l+"\u300d\u4e2d\u5e74\u7ea7\u300c"+r+"\u300d\u7684\u300c"+q+"\u300d\u5217\u6ca1\u6709\u586b\u5199"))
return o}}
A.bu.prototype={
G(a){var t,s,r,q,p,o,n=this,m=n.e.a5(a,"tier_pick \u7684\u6570\u503c"),l=n.f.bl(a,"tier_pick \u7684\u6863\u4f4d"),k=a.d
if(k!=null)k.bm(n.a,m,l)
for(k=l.a,t=m.a,s=m.b,r=0;r<k.length;++r){q=k[r]
p=l.cF(r)
o=q.b
if(t.l(0,o.b).n(0,o.a.l(0,s))>=0)o=p==null||t.l(0,p.b).n(0,p.a.l(0,s))<0
else o=!1
if(o){k=q.d
t=n.r
if(!k.C(t)||k.h(0,t)==null)throw A.a(a.F(n,"E_TIER","\u7b2c "+(r+1)+" \u6863\u7f3a\u5c11\u300c"+t+"\u300d"))
return k.h(0,t)}}throw A.a(a.F(n,"E_TIER_NO_MATCH","\u6570\u503c "+m.B()+" \u4e0d\u5728\u4efb\u4f55\u6863\u4f4d\u5185"))}}
A.bS.prototype={
G(a){var t,s,r,q,p,o,n,m,l,k,j,i,h,g=this,f=g.e.a5(a,"tiered \u7684\u6570\u503c"),e=g.f.bl(a,"tiered \u7684\u6863\u4f4d"),d=a.d
if(d!=null)d.bm(g.a,f,e)
t=$.G()
for(d=e.a,s=d.length,r=f.a,q=f.b,p=g.r,o=0;o<d.length;d.length===s||(0,A.i)(d),++o){n=d[o]
m=n.d.h(0,"add")
if(!(m instanceof A.k))A.K(a.F(g,"E_TIER","\u7b2c "+(n.a+1)+" \u6863\u7f3a\u5c11\u6570\u503c\u300cadd\u300d"))
if(p){l=n.c
if(l==null)k=f
else k=r.l(0,l.b).n(0,l.a.l(0,q))<=0?f:l
l=n.b
j=k.a
i=l.b
l=l.a
h=k.b
if(j.l(0,i).n(0,l.l(0,h))>0){l=A.r(j.l(0,i).a2(0,l.l(0,h)),h.l(0,i))
l=A.r(l.a.l(0,m.a),l.b.l(0,m.b))
j=l.b
i=t.b
t=A.r(t.a.l(0,j).H(0,l.a.l(0,i)),i.l(0,j))}}else{l=n.b
if(r.l(0,l.b).n(0,l.a.l(0,q))>=0){l=n.c
l=l==null||r.l(0,l.b).n(0,l.a.l(0,q))<0}else l=!1
if(l){l=A.r(r.l(0,m.a),q.l(0,m.b))
j=l.b
i=t.b
t=A.r(t.a.l(0,j).H(0,l.a.l(0,i)),i.l(0,j))}}l=t.a
l=l.a?new A.k(l.J(0),t.b):t
j=$.dl()
if(l.a.l(0,j.b).n(0,j.a.l(0,l.b))>=0||t.b.gan(0)>256)A.K(a.F(g,"E_OVERFLOW","\u8ba1\u7b97\u7ed3\u679c\u8d85\u51fa\u5141\u8bb8\u8303\u56f4\uff08\u7edd\u5bf9\u503c\u987b\u5c0f\u4e8e 10 \u7684 15 \u6b21\u65b9\u4e14\u7cbe\u5ea6\u6709\u9650\uff09"))}return t}}
A.bR.prototype={
G(a9){var t,s,r,q,p,o,n,m,l,k,j,i,h,g,f,e,d,c,b,a,a0,a1,a2,a3=this,a4=a3.e.a5(a9,"segmented \u7684\u8d77\u70b9"),a5=a3.f,a6=a5.a5(a9,"segmented \u7684\u957f\u5ea6"),a7=a3.r.a5(a9,"segmented \u7684\u57fa\u7840\u5355\u4ef7"),a8=a3.w.bl(a9,"segmented \u7684\u6863\u4f4d")
if(a6.a.a)throw A.a(a9.F(a5,"E_RANGE","segmented \u7684\u957f\u5ea6\u4e0d\u80fd\u4e3a\u8d1f\u6570"))
a5=a9.d
if(a5!=null)a5.bm(a3.a,a4,a8)
t=a4.H(0,a6)
s=A.bs([a4,t],u.G)
for(a5=a8.a,r=a5.length,q=a4.b,p=a4.a,o=t.b,n=t.a,m=u._,l=0;l<a5.length;a5.length===r||(0,A.i)(a5),++l){k=a5[l]
j=A.e([k.b],m)
i=k.c
if(i!=null)j.push(i)
i=j.length
h=0
for(;h<j.length;j.length===i||(0,A.i)(j),++h){g=j[h]
f=g.a
e=g.b
if(f.l(0,q).n(0,p.l(0,e))>0&&f.l(0,o).n(0,n.l(0,e))<0)s.j(0,g)}}d=A.E(s,s.$ti.c)
B.a.W(d)
c=$.G()
for(b=0;a=b+1,r=d.length,a<r;b=a){if(!(b<r))return A.b(d,b)
a0=d[b]
for(r=a5.length,q=a0.a,p=a0.b,a1=a7,l=0;l<a5.length;a5.length===r||(0,A.i)(a5),++l){k=a5[l]
o=k.b
if(q.l(0,o.b).n(0,o.a.l(0,p))>=0){o=k.c
o=o==null||q.l(0,o.b).n(0,o.a.l(0,p))<0}else o=!1
if(o){a2=k.d.h(0,"add")
if(!(a2 instanceof A.k))A.K(a9.F(a3,"E_TIER","\u7b2c "+(k.a+1)+" \u6863\u7f3a\u5c11\u6570\u503c\u300cadd\u300d"))
o=a2.b
n=a1.b
a1=A.r(a1.a.l(0,o).H(0,a2.a.l(0,n)),n.l(0,o))}}if(!(a<d.length))return A.b(d,a)
r=d[a]
o=r.b
p=A.r(r.a.l(0,p).a2(0,q.l(0,o)),o.l(0,p))
p=A.r(a1.a.l(0,p.a),a1.b.l(0,p.b))
o=p.b
q=c.b
c=A.r(c.a.l(0,o).H(0,p.a.l(0,q)),q.l(0,o))
r=c.a
r=r.a?new A.k(r.J(0),c.b):c
q=$.dl()
if(r.a.l(0,q.b).n(0,q.a.l(0,r.b))>=0||c.b.gan(0)>256)A.K(a9.F(a3,"E_OVERFLOW","\u8ba1\u7b97\u7ed3\u679c\u8d85\u51fa\u5141\u8bb8\u8303\u56f4\uff08\u7edd\u5bf9\u503c\u987b\u5c0f\u4e8e 10 \u7684 15 \u6b21\u65b9\u4e14\u7cbe\u5ea6\u6709\u9650\uff09"))}return c},
gD(a){return this.f}}
A.dr.prototype={
bR(a,b,c){var t,s,r,q,p
u.ge.a(c)
a.R(b)
t=A.jC(a,b,b.G(a))
for(s=t.length,r=a.f,q=0;q<t.length;t.length===s||(0,A.i)(t),++q){p=t[q]
a.R(this)
B.a.j(r,p)
try{c.$0()}finally{if(0>=r.length)return A.b(r,-1)
r.pop()}}}}
A.cp.prototype={
G(a){var t={}
t.a=$.G()
this.bR(a,this.x,new A.f9(t,this,a))
return t.a}}
A.f9.prototype={
$0(){var t,s=this.b,r=this.c
if(s.y.a7(r,"sum \u7684\u7b5b\u9009\u6761\u4ef6")){t=this.a
t.a=A.h5(r,s,t.a.H(0,s.z.a5(r,"sum \u7684\u53d6\u503c")))}},
$S:5}
A.cD.prototype={
G(a){var t={}
t.a=0
this.bR(a,this.x,new A.er(t,this,a))
return A.r(A.n(t.a),A.n(1))}}
A.er.prototype={
$0(){if(this.b.y.a7(this.c,"count \u7684\u7b5b\u9009\u6761\u4ef6"))++this.a.a},
$S:5}
A.cE.prototype={
gab(){return"entries"},
G(a){var t,s,r,q,p,o,n,m=A.o(u.N,u.G)
this.bR(a,this.x,new A.ex(this,a,m))
t=m.$ti.k("O<1>")
s=A.E(new A.O(m,t),t.k("p.E"))
B.a.W(s)
t=A.e([],u.gS)
for(r=s.length,q=u.e2,p=0;p<s.length;s.length===r||(0,A.i)(s),++p){o=s[p]
n=m.h(0,o)
n.toString
t.push(new A.M(o,n,q))}return new A.bJ(t)}}
A.ex.prototype={
$0(){var t,s,r,q,p=this.a,o=this.b
if(!p.z.a7(o,"group_sum \u7684\u7b5b\u9009\u6761\u4ef6"))return
t=p.y.bk(o,"group_sum \u7684\u5206\u7ec4\u952e")
s=p.Q.a5(o,"group_sum \u7684\u53d6\u503c")
r=this.c
q=r.h(0,t)
r.i(0,t,A.h5(o,p,(q==null?$.G():q).H(0,s)))},
$S:5}
A.bn.prototype={
gab(){return"pieces"},
G(c0){var t,s,r,q,p,o,n,m,l,k,j,i,h,g,f,e,d,c,b,a,a0,a1,a2,a3,a4,a5,a6,a7,a8,a9,b0,b1,b2,b3,b4,b5,b6,b7,b8=this,b9=b8.e
c0.R(b9)
q=A.jC(c0,b9,b9.G(c0))
p=b8.r
o=p.bl(c0,"allocate \u7684\u533a\u95f4\u8868")
t=A.e([],u.dE)
for(n=q.length,m=c0.f,l=b8.f,k=u.N,j=u.X,i=0;i<q.length;q.length===n||(0,A.i)(q),++i){h=q[i]
c0.R(b8)
s=h.h(0,"key")
r=h.h(0,"value")
if(typeof s!="string"||!(r instanceof A.k))throw A.a(c0.F(b9,"E_TYPE","allocate \u7684\u5206\u7ec4\u5fc5\u987b\u662f\u300c\u6587\u672c\u952e \u2192 \u6570\u503c\u300d"))
if(r.a.a)throw A.a(c0.F(b9,"E_RANGE","allocate \u7684\u5206\u7ec4\u300c"+s+"\u300d\u6570\u91cf\u4e3a\u8d1f\u6570"))
B.a.j(m,A.j(["key",s,"value",r],k,j))
try{J.b0(t,new A.db(s,l.a5(c0,"allocate \u7684\u6392\u5e8f\u5355\u4ef7"),r))}finally{if(0>=m.length)return A.b(m,-1)
m.pop()}}J.kB(t,new A.ee())
g=c0.d
if(g!=null)g.bm(b8.a,J.ky(t,$.G(),new A.ef(),u.G),o)
f=A.e([],u.d)
e=$.G()
for(b9=t,n=b9.length,l=o.a,i=0;i<b9.length;b9.length===n||(0,A.i)(b9),++i){d=b9[i]
c=d.c
b=c.a
a=b.n(0,$.Z())
if(a===0)continue
a=e.a
c=c.b
a0=e.b
a1=A.r(a.l(0,c).H(0,b.l(0,a0)),a0.l(0,c))
a2=$.G()
for(a3=d.a,a4=a1.a,a5=a1.b,a6=0;a6<l.length;++a6){a7=l[a6]
a8=o.cF(a6)
a9=a7.b
b0=a.l(0,a9.b).n(0,a9.a.l(0,a0))>=0?e:a9
if(a8==null)b1=a1
else b1=a4.l(0,a8.b).n(0,a8.a.l(0,a5))<=0?a1:a8
b2=b1.a
b3=b0.b
b4=b0.a
b5=b1.b
if(b2.l(0,b3).n(0,b4.l(0,b5))<=0)continue
c0.R(b8)
r=A.r(b2.l(0,b3).a2(0,b4.l(0,b5)),b5.l(0,b3))
b2=r.b
b3=r.a
b4=a2.b
a2=A.r(a2.a.l(0,b2).H(0,b3.l(0,b4)),b4.l(0,b2))
b4=A.o(k,j)
b4.i(0,"key",a3)
b4.i(0,"quantity",r)
b4.i(0,"from",b0)
b4.i(0,"to",b1)
b4.i(0,"band.index",A.r(A.n(a6),A.n(1)))
b4.i(0,"band.from",a9)
b4.i(0,"band.to",a8)
for(b5=a7.d,b5=new A.b5(b5,b5.r,b5.e,A.v(b5).k("b5<1,2>"));b5.m();){b6=b5.d
b4.i(0,"band."+b6.a,b6.b)}B.a.j(m,b4)
b7=new A.eg(b8,c0).$0()
b4.i(0,"rate",b7)
b2=A.r(b3.l(0,b7.a),b2.l(0,b7.b))
b3=b2.a
b3=b3.a?new A.k(b3.J(0),b2.b):b2
b5=$.dl()
if(b3.a.l(0,b5.b).n(0,b5.a.l(0,b3.b))>=0||b2.b.gan(0)>256)A.K(c0.F(b8,"E_OVERFLOW","\u8ba1\u7b97\u7ed3\u679c\u8d85\u51fa\u5141\u8bb8\u8303\u56f4\uff08\u7edd\u5bf9\u503c\u987b\u5c0f\u4e8e 10 \u7684 15 \u6b21\u65b9\u4e14\u7cbe\u5ea6\u6709\u9650\uff09"))
b4.i(0,"amount",b2)
B.a.j(f,b4)}a=!1
b=a2.a.n(0,b)
if(b===0)c=a2.b.n(0,c)===0
else c=a
if(!c)throw A.a(c0.F(p,"E_ALLOCATE_UNCOVERED","\u5206\u7ec4\u300c"+a3+"\u300d\u4ece "+e.B()+" \u5230 "+a1.B()+" \u7684\u6570\u91cf\u6ca1\u6709\u88ab\u533a\u95f4\u8868\u5b8c\u6574\u8986\u76d6\uff1b\u533a\u95f4\u8868\u5e94\u4ece 0 \u8d77\u8fde\u7eed\u8986\u76d6\u5168\u90e8\u6570\u91cf"))
e=a1}return new A.aL(f)}}
A.ee.prototype={
$2(a,b){var t,s=u.eb
s.a(a)
s.a(b)
t=a.b.n(0,b.b)
return t!==0?t:B.c.n(a.a,b.a)},
$S:32}
A.ef.prototype={
$2(a,b){return u.G.a(a).H(0,u.eb.a(b).c)},
$S:33}
A.eg.prototype={
$0(){try{var t=this.a.w.a5(this.b,"allocate \u7684\u533a\u95f4\u5355\u4ef7")
return t}finally{t=this.b.f
if(0>=t.length)return A.b(t,-1)
t.pop()}},
$S:34}
A.aX.prototype={
G(a){return this.e}}
A.ev.prototype={
be(a,b){var t,s,r,q,p,o,n,m,l,k,j="\u8bfe\u6b21",i=null,h="rewardHours",g="startTime",f="timezone"
u.f.a(a)
A.D(a,B.cS,b,j)
t=A.A(a,"type",b,j)
if(!B.a2.t(0,t))throw A.a(A.d("E_INPUT","\u8bfe\u578b\u300c"+t+"\u300d\u4e0d\u652f\u6301\uff1b\u53ef\u9009\uff1a"+B.a2.A(0,"\u3001"),A.f(b,"type"),i))
s=A.hs(a,"noShow",b,j)
r=this.dt(a,b)
q=A.bA(a,h,b,j)
if(q!=null&&q.a.a)throw A.a(A.d("E_INPUT","\u5956\u52b1\u8bfe\u65f6\u4e0d\u80fd\u4e3a\u8d1f\u6570",A.f(b,h),i))
p=A.F(a,"date",b,j)
o=p==null?i:A.cL(p,A.f(b,"date"),"\u8bfe\u6b21\u672c\u5730\u65e5\u671f")
n=A.F(a,g,b,j)
if(n!=null){m=$.kp()
m=!m.b.test(n)}else m=!1
if(m)throw A.a(A.d("E_DATE","\u5f00\u59cb\u65f6\u95f4\u300c"+n+"\u300d\u5e94\u4e3a HH:mm",A.f(b,g),i))
l=A.F(a,f,b,j)
if(l!=null){m=$.hE()
m=!m.b.test(l)}else m=!1
if(m)throw A.a(A.d("E_DATE","\u65f6\u533a\u300c"+l+"\u300d\u4e0d\u662f\u6709\u6548\u7684 IANA \u65f6\u533a\u540d",A.f(b,f),i))
k=A.F(a,"utc",b,j)
if(k!=null)A.i0(k,A.f(b,"utc"))
m=A.o(u.N,u.X)
m.i(0,"lesson.id",A.F(a,"id",b,j))
m.i(0,"lesson.type",t)
m.i(0,"lesson.noShow",s===!0)
s=r==null
m.i(0,"lesson.minutes",s?i:A.r(A.n(r),A.n(1)))
m.i(0,"lesson.hours",s?i:A.r(A.n(r),A.n(1)).aV(0,$.iw()))
s=o==null
m.i(0,"lesson.date",s?i:o.p(0))
m.i(0,"lesson.weekday",s?i:A.r(A.n(o.gcJ()),A.n(1)))
m.i(0,"lesson.startTime",n)
m.i(0,"lesson.timezone",l)
m.i(0,"lesson.utc",k)
m.i(0,"lesson.rewardHours",q)
m.i(0,"lesson.institutionId",A.F(a,"institutionId",b,j))
m.u(0,this.bg("lesson",a.h(0,"fields"),A.f(b,"fields")))
return m},
dt(a,b){var t,s,r
u.f.a(a)
t=A.an(a,"minutes",b,"\u8bfe\u6b21",null,0)
s=A.bA(a,"hours",b,"\u8bfe\u6b21")
if(s==null)return t
r=s.l(0,$.iw()).bY()
if(r==null||r<0)throw A.a(A.d("E_INPUT","\u8bfe\u65f6 "+s.B()+" \u4e0d\u80fd\u6362\u7b97\u6210\u6574\u6570\u5206\u949f",A.f(b,"hours"),null))
if(t!=null&&t!==r)throw A.a(A.d("E_INPUT","\u8bfe\u6b21\u540c\u65f6\u7ed9\u51fa\u7684 minutes \u4e0e hours \u4e0d\u4e00\u81f4",b,null))
return r},
aW(a,b,c){var t,s,r,q,p="customHourlyRate"
u.b.a(a)
t=a==null?B.e:a
A.D(t,B.dO,b,"\u5b66\u751f")
s=A.bA(t,p,b,"\u5b66\u751f")
if(s!=null&&s.a.a)throw A.a(A.d("E_INPUT","\u5b66\u751f\u81ea\u5b9a\u4e49\u65f6\u85aa\u4e0d\u80fd\u4e3a\u8d1f\u6570",A.f(b,p),null))
r=A.o(u.N,u.X)
q=A.F(t,"id",b,"\u5b66\u751f")
r.i(0,"student.id",q==null?c:q)
r.i(0,"student.customHourlyRate",s)
r.u(0,this.bg("student",t.h(0,"fields"),A.f(b,"fields")))
return r},
cX(a,b){return this.aW(a,b,null)},
bo(a,b){var t,s,r="\u8bd5\u542c\u4fe1\u606f"
if(a==null)return B.b0
t=A.u(a,b,r)
A.D(t,B.dh,b,r)
s=A.F(t,"kind",b,r)
if(s!=null&&!B.dA.t(0,s))throw A.a(A.d("E_INPUT","\u8bd5\u542c\u7c7b\u578b\u300c"+s+"\u300d\u4e0d\u652f\u6301\uff1b\u53ef\u9009\uff1anew_sign\u3001expand",A.f(b,"kind"),null))
return A.j(["trial.kind",s,"trial.converted",A.hs(t,"converted",b,r)],u.N,u.X)},
bS(a,b){var t,s
if(a==null)return B.aT
t=A.u(a,b,"\u673a\u6784")
A.D(t,B.dq,b,"\u673a\u6784")
s=A.o(u.N,u.X)
s.i(0,"institution.id",A.F(t,"id",b,"\u673a\u6784"))
s.u(0,this.bg("institution",t.h(0,"fields"),A.f(b,"fields")))
return s},
bg(a,b,c){var t,s,r,q,p,o,n,m,l,k,j,i,h=null,g=A.o(u.N,u.X)
for(t=this.a,s=A.v(t).k("P<2>"),r=new A.P(t,t.r,t.e,s),q="field."+a+".";r.m();){p=r.d
if(p.c===a)g.i(0,q+p.b,h)}if(b==null)return g
o=A.u(b,c,"\u81ea\u5b9a\u4e49\u5b57\u6bb5")
for(r=o.gL(),r=r.gv(r),p=c+"/";r.m();){n=r.gq()
for(m=new A.P(t,t.r,t.e,s),l=n.a,k=h;m.m();){j=m.d
if(j.c===a)i=j.a===l||j.b===l
else i=!1
if(i)k=j}if(k==null){if(B.c.t(l,":"))continue
throw A.a(A.d("E_UNKNOWN_FIELD","\u89c4\u5219\u5305\u6ca1\u6709\u58f0\u660e "+a+" \u5b57\u6bb5\u300c"+l+"\u300d",A.f(c,l),h))}m=k.b
if(o.C(k.a)&&o.C(m))throw A.a(A.d("E_INPUT","\u5b57\u6bb5\u300c"+m+"\u300d\u540c\u65f6\u7528\u5b57\u6bb5 ID \u548c key \u7ed9\u51fa\u4e86\u503c",A.f(c,l),h))
i=k.e
n=n.b
l=A.h(l,"~","~0")
g.i(0,q+m,i.aB(n,p+A.h(l,"/","~1"),"\u5b57\u6bb5\u300c"+k.d+"\u300d"))}return g}}
A.hz.prototype={
$4(a,b,c,d){var t,s,r,q,p,o,n,m
u.aX.a(c)
u.f.a(d)
t=u.N
s=u.X
r=A.o(t,s)
r.i(0,"gate",a)
r.i(0,"title",B.aV.h(0,a))
r.i(0,"status",b)
r.u(0,d)
q=A.e([],u.d)
for(p=c.length,o=0;o<c.length;c.length===p||(0,A.i)(c),++o){n=c[o]
q.push(A.j(["code",n.a,"message",n.b,"path",n.c,"via",n.d,"aiText",n.gaf()],t,s))}r.i(0,"errors",q)
B.a.j(this.a,r)
for(r=c.length,q=this.b,o=0;o<c.length;c.length===r||(0,A.i)(c),++o){n=c[o]
p=A.j(["code",n.a,"message",n.b,"path",n.c,"via",n.d,"aiText",n.gaf()],t,s)
m=A.aT(t,s)
m.u(0,p)
m.i(0,"gate",a)
B.a.j(q,m)}},
$3(a,b,c){return this.$4(a,b,c,B.e)},
$S:35}
A.hA.prototype={
$1(a){return u.B.a(a).d.length!==0},
$S:36}
A.hB.prototype={
$1(a){u.B.a(a)
return A.d("E_COVERAGE","\u6d4b\u8bd5\u8986\u76d6\u4e0d\u8db3\uff1a"+a.c+"\uff0c\u7f3a\u5c11\u4ee5\u4e0b\u60c5\u51b5\u7684\u6d4b\u8bd5\u6837\u4f8b\uff1a"+B.a.A(a.d,"\u3001")+"\u3002\u8bf7\u5728 tests \u4e2d\u8865\u5145\u80fd\u8d70\u5230\u8fd9\u4e9b\u60c5\u51b5\u7684\u6d4b\u8bd5\uff08\u5199\u660e expect \u9884\u671f\u91d1\u989d\uff09",a.b,null)},
$S:37}
A.b3.prototype={}
A.hu.prototype={
$1(a){return u.t.a(a).a===this.a.f},
$S:3}
A.hv.prototype={
$1(a){return u.t.a(a).b===this.a.w},
$S:3}
A.hw.prototype={
$1(a){return A.eR(u.t.a(a).b)},
$S:39}
A.hx.prototype={
$2(a,b){var t=u.bL
t.a(a)
t.a(b)
return a.n(0,b)>=0?a:b},
$S:40}
A.hy.prototype={
$1(a){return u.t.a(a).c===this.a.e},
$S:3}
A.h1.prototype={
$1(a){return u.t.a(a).a===this.a},
$S:3}
A.ct.prototype={
bi(){var t,s=this,r=s.a
if(B.c.X(r,"\ufeff"))s.d=1
s.ae()
t=s.bI(0,"")
s.ae()
if(s.d<r.length)s.Y("JSON \u672b\u5c3e\u6709\u591a\u4f59\u5185\u5bb9")
return t},
Z(a,b){var t=this.a,s=t.length,r=this.d,q=1,p=1,o=0
for(;;){if(!(o<r&&o<s))break
if(!(o<s))return A.b(t,o)
if(t.charCodeAt(o)===10){++q
p=1}else ++p;++o}throw A.a(A.d(b,this.b+"\u7b2c "+q+" \u884c\u7b2c "+p+" \u5217\uff1a"+a,"",null))},
Y(a){return this.Z(a,"E_JSON")},
ae(){var t,s,r,q
for(t=this.a,s=t.length;r=this.d,r<s;){if(!(r>=0))return A.b(t,r)
q=t.charCodeAt(r)
if(q===32||q===9||q===10||q===13)this.d=r+1
else break}},
bI(a,b){var t,s,r,q=this,p=q.c
if(a>p)q.Z("JSON \u5d4c\u5957\u8d85\u8fc7 "+p+" \u5c42","E_LIMIT_DEPTH")
p=q.a
t=p.length
if(q.d>=t)q.Y("JSON \u610f\u5916\u7ed3\u675f")
s=q.d
if(!(s>=0&&s<t))return A.b(p,s)
r=p.charCodeAt(s)
switch(r){case 123:return q.dE(a,b)
case 91:return q.dC(a,b)
case 34:return q.co()
case 116:q.bA("true")
return!0
case 102:q.bA("false")
return!1
case 110:q.bA("null")
return null}if(r!==45)t=r>=48&&r<=57
else t=!0
if(t)return q.dD()
if(B.c.aF(p,"NaN",s)||B.c.aF(p,"Infinity",s)||B.c.aF(p,"+",s))q.Z("\u4e0d\u652f\u6301 NaN\u3001Infinity \u6216\u5e26\u6b63\u53f7\u7684\u6570\u5b57","E_NUMBER_FORMAT")
q.Y("\u65e0\u6cd5\u8bc6\u522b\u7684\u5b57\u7b26\u300c"+A.ak(r)+"\u300d")},
bA(a){var t=this
if(!B.c.aF(t.a,a,t.d))t.Y("\u65e0\u6cd5\u8bc6\u522b\u7684\u5b57\u9762\u91cf")
t.d=t.d+a.length},
dE(a,b){var t,s,r,q,p,o,n,m,l,k=this;++k.d
t=A.o(u.N,u.X)
k.ae()
s=k.d
r=k.a
q=r.length
if(s<q){if(!(s>=0))return A.b(r,s)
p=r.charCodeAt(s)===125}else p=!1
if(p){k.d=s+1
return t}for(s=b+"/",p=a+1,o=b.length===0;;){k.ae()
n=k.d
if(n<q){if(!(n>=0&&n<q))return A.b(r,n)
n=r.charCodeAt(n)!==34}else n=!0
if(n)k.Y("\u5bf9\u8c61\u7684\u952e\u5fc5\u987b\u662f\u5b57\u7b26\u4e32")
m=k.co()
if(B.dI.t(0,m))k.Z("\u4e0d\u5141\u8bb8\u4f7f\u7528\u5371\u9669\u952e\u540d\u300c"+m+"\u300d","E_JSON_DANGEROUS_KEY")
if(t.C(m))k.Z("\u5bf9\u8c61 "+(o?"/":b)+" \u4e2d\u952e\u300c"+m+"\u300d\u91cd\u590d","E_JSON_DUPLICATE_KEY")
k.ae()
n=k.d
if(n<q){if(!(n>=0&&n<q))return A.b(r,n)
n=r.charCodeAt(n)!==58}else n=!0
if(n)k.Y("\u7f3a\u5c11\u5192\u53f7");++k.d
k.ae()
n=A.h(m,"~","~0")
t.i(0,m,k.bI(p,s+A.h(n,"/","~1")))
k.ae()
if(k.d>=q)k.Y("\u5bf9\u8c61\u6ca1\u6709\u7ed3\u675f")
n=k.d
if(!(n>=0&&n<q))return A.b(r,n)
l=r.charCodeAt(n)
if(l===44){k.d=n+1
continue}if(l===125){k.d=n+1
return t}k.Y("\u5bf9\u8c61\u6210\u5458\u4e4b\u95f4\u7f3a\u5c11\u9017\u53f7")}},
dC(a,b){var t,s,r,q,p,o,n,m=this;++m.d
t=[]
m.ae()
s=m.d
r=m.a
q=r.length
if(s<q){if(!(s>=0))return A.b(r,s)
p=r.charCodeAt(s)===93}else p=!1
if(p){m.d=s+1
return t}for(s=b+"/",p=a+1;;){m.ae()
o=t.length
o=A.h(""+o,"~","~0")
t.push(m.bI(p,s+A.h(o,"/","~1")))
m.ae()
if(m.d>=q)m.Y("\u6570\u7ec4\u6ca1\u6709\u7ed3\u675f")
o=m.d
if(!(o>=0&&o<q))return A.b(r,o)
n=r.charCodeAt(o)
if(n===44){m.d=o+1
continue}if(n===93){m.d=o+1
return t}m.Y("\u6570\u7ec4\u5143\u7d20\u4e4b\u95f4\u7f3a\u5c11\u9017\u53f7")}},
co(){var t,s,r,q,p,o,n,m=this,l="\u975e\u6cd5 Unicode\uff1a\u7f3a\u5c11\u4f4e\u4f4d\u4ee3\u7406\u9879",k="E_JSON_UNICODE",j="\u975e\u6cd5 Unicode\uff1a\u4ee3\u7406\u9879\u4e0d\u6210\u5bf9",i="\u975e\u6cd5 Unicode\uff1a\u5355\u72ec\u7684\u4f4e\u4f4d\u4ee3\u7406\u9879";++m.d
t=new A.al("")
for(s=m.a,r=s.length;;){if(m.d>=r)m.Y("\u5b57\u7b26\u4e32\u6ca1\u6709\u7ed3\u675f")
q=m.d
if(!(q>=0&&q<r))return A.b(s,q)
p=s.charCodeAt(q)
if(p===34){m.d=q+1
s=t.a
return s.charCodeAt(0)==0?s:s}if(p<32)m.Y("\u5b57\u7b26\u4e32\u4e2d\u4e0d\u80fd\u5305\u542b\u672a\u8f6c\u4e49\u7684\u63a7\u5236\u5b57\u7b26")
if(p===92){if(++m.d>=r)m.Y("\u8f6c\u4e49\u5e8f\u5217\u4e0d\u5b8c\u6574")
q=m.d
if(!(q>=0&&q<r))return A.b(s,q)
m.d=q+1
switch(s.charCodeAt(q)){case 34:q=A.ak(34)
t.a+=q
break
case 92:q=A.ak(92)
t.a+=q
break
case 47:q=A.ak(47)
t.a+=q
break
case 98:q=A.ak(8)
t.a+=q
break
case 102:q=A.ak(12)
t.a+=q
break
case 110:q=A.ak(10)
t.a+=q
break
case 114:q=A.ak(13)
t.a+=q
break
case 116:q=A.ak(9)
t.a+=q
break
case 117:o=m.cq()
if(o>=55296&&o<=56319){if(!B.c.aF(s,"\\u",m.d))m.Z(l,k)
m.d+=2
n=m.cq()
if(n<56320||n>57343)m.Z(j,k)
q=A.ak(o)
t.a=(t.a+=q)+A.ak(n)}else if(o>=56320&&o<=57343)m.Z(i,k)
else{q=A.ak(o)
t.a+=q}break
default:m.Y("\u4e0d\u652f\u6301\u7684\u8f6c\u4e49\u5e8f\u5217")}continue}if(p>=55296&&p<=56319){if(m.d+1>=r)m.Z(l,k)
q=m.d+1
if(!(q>=0&&q<r))return A.b(s,q)
n=s.charCodeAt(q)
if(n<56320||n>57343)m.Z(j,k)
q=A.ak(p)
t.a=(t.a+=q)+A.ak(n)
m.d+=2
continue}if(p>=56320&&p<=57343)m.Z(i,k)
q=A.ak(p)
t.a+=q;++m.d}},
cq(){var t,s,r,q=this,p=q.a
if(q.d+4>p.length)q.Y("\\u \u8f6c\u4e49\u4e0d\u5b8c\u6574")
t=q.d
s=B.c.a8(p,t,t+4)
r=A.iV(s,16)
if(r!=null){p=A.a4("^[0-9a-fA-F]{4}$",!0)
p=!p.b.test(s)}else p=!0
if(p)q.Y("\\u \u8f6c\u4e49\u5fc5\u987b\u662f 4 \u4f4d\u5341\u516d\u8fdb\u5236")
q.d+=4
return r},
dD(){var t,s,r,q,p,o=this,n="E_NUMBER_FORMAT",m="E_NUMBER_RANGE",l=o.d,k=o.a,j=k.length
if(!(l>=0&&l<j))return A.b(k,l)
if(k.charCodeAt(l)===45){t=l+1
o.d=t}else t=l
for(;;){if(t<j){s=k.charCodeAt(t)
s=s>=48&&s<=57||s===46||s===101||s===69||s===43||s===45}else s=!1
if(!s)break;++t
o.d=t}r=B.c.a8(k,l,t)
if(B.c.t(r,"e")||B.c.t(r,"E")){o.d=l
o.Z("\u6570\u5b57\u300c"+r+"\u300d\u4f7f\u7528\u4e86\u6307\u6570\u5f62\u5f0f\uff0c\u8bf7\u6539\u5199\u4e3a\u666e\u901a\u5c0f\u6570",n)}q=A.aW(r)
if(q==null){o.d=l
o.Z("\u6570\u5b57\u300c"+r+"\u300d\u683c\u5f0f\u4e0d\u6b63\u786e\uff08\u4e0d\u5141\u8bb8\u524d\u5bfc\u96f6\u3001\u6b63\u53f7\u6216\u7f3a\u5c11\u5c0f\u6570\u4f4d\uff09",n)}p=B.c.aJ(r,".")
if(p>=0&&r.length-p-1>18){o.d=l
o.Z("\u6570\u5b57\u300c"+r+"\u300d\u5c0f\u6570\u4f4d\u8d85\u8fc7 18 \u4f4d",m)}k=q.a
k=k.a?new A.k(k.J(0),q.b):q
if(k.n(0,$.kq())>=0){o.d=l
o.Z("\u6570\u5b57\u300c"+r+"\u300d\u8d85\u51fa\u5141\u8bb8\u8303\u56f4\uff08\u7edd\u5bf9\u503c\u987b\u5c0f\u4e8e 10 \u7684 15 \u6b21\u65b9\uff09",m)}return q}}
A.a2.prototype={}
A.e6.prototype={}
A.bh.prototype={}
A.bl.prototype={}
A.fg.prototype={}
A.fk.prototype={
gba(){var t,s=this,r=s.r
if(r===$){t=A.cw(s.a.h(0,"id"))
s.r!==$&&A.cA()
s.r=t
r=t}return r},
gel(){var t,s=this,r=s.w
if(r===$){t=B.c.bp(A.cw(s.a.h(0,"salary_rule_kind")))
s.w!==$&&A.cA()
s.w=t
r=t}return r},
cg(a){var t,s,r,q,p="W_LEGACY_JSON_INVALID",o=B.c.bp(A.cw(this.a.h(0,a)))
if(J.c8(o)===0)return null
try{t=new A.ct(o,a,100).bi()
if(u.f.b(t))return t
B.a.j(this.e,new A.a2(p,a+" \u4e0d\u662f JSON \u5bf9\u8c61\uff0c\u6309\u672a\u914d\u7f6e\u5904\u7406\uff08\u4e0e\u65e7\u4ee3\u7801\u4e00\u81f4\uff09"))}catch(r){q=A.aI(r)
if(q instanceof A.I){s=q
B.a.j(this.e,new A.a2(p,a+" \u65e0\u6cd5\u89e3\u6790\uff08"+s.b+"\uff09\uff0c\u6309\u672a\u914d\u7f6e\u5904\u7406"))}else throw r}return null},
d6(){var t,s,r,q,p,o,n,m,l,k,j,i=this.cg("student_hour_bonus_rule_json")
if(i==null)return null
t=A.e([],u.bf)
s=i.h(0,"tiers")
if(u.j.b(s))for(r=s.length,q=u.f,p=0;p<s.length;s.length===r||(0,A.i)(s),++p){o=s[p]
if(!q.b(o))continue
n=o.h(0,"afterHours")
m=$.G()
n=A.b_(n,m)
n.toString
m=A.b_(o.h(0,"addPerHour"),m)
m.toString
if(n.a.a||m.a.a)continue
B.a.j(t,new A.bl(n,m))}B.a.a6(t,new A.fl())
l=i.h(0,"trialFlat")
if(u.f.b(l)){r=A.o(u.N,u.G)
for(p=0;p<4;++p){k=B.aF[p]
q=A.b_(l.h(0,k),$.G())
q.toString
r.i(0,k,q)}j=r}else j=null
return new A.fg(J.H(i.h(0,"enabled"),!0),t,j)},
dn(){var t,s,r=this.cg("complex_salary_rule_json")
if(r==null)return!1
t=r.h(0,"baseTiers")
s=u.j.b(t)&&!J.kC(t,u.f).ga0(0)
return!J.H(r.h(0,"enabled"),!1)&&!A.b_(r.h(0,"taskHours"),$.G()).a.a&&s},
aM(){var t,s,r,q,p,o,n,m,l,k,j,i,h,g,f,e,d,c,b,a,a0,a1,a2,a3,a4=this,a5=null,a6="parttime_fulltime",a7="N_COMBINATION",a8="official.wenxiaoxing-parttime",a9="official.grade-hourly-overtime",b0="W_KIND_MISMATCH",b1="overtimeEnabled",b2=a4.d6(),b3=a4.dn(),b4=a4.a,b5=A.mm(b4.h(0,"overtime_bonus_enabled")),b6=A.b_(b4.h(0,"monthly_hour_quota"),a5),b7=b5&&b6!=null&&b6.n(0,$.G())>0&&!b3,b8=b2==null
if(!b8){t=b2.a
if(!(t&&b2.b.length!==0)){t=t&&b2.c!=null
s=t}else s=!0}else s=!1
r=a4.gel()
q=r==="fulltime"?a6:r
p=a5
if(b3){t=a4.f
B.a.j(t,new A.a2("N_FULLTIME","\u5f00\u542f\u4e86\u5168\u804c\u85aa\u8d44\u8ba1\u7b97\uff08\u5e95\u85aa + \u4efb\u52a1\u8bfe\u65f6 + \u9636\u68af\uff09\u3002\u5168\u804c\u7b97\u6cd5\u6ca1\u6709\u5b98\u65b9\u89c4\u5219\u5305\uff1a\u53ef\u4ee5\u6682\u65f6\u4fdd\u7559\u65e7\u7b97\u6cd5\uff0c\u6216\u5236\u4f5c\u81ea\u5236\u89c4\u5219\u5305\u540e\u7ed1\u5b9a"))
if(s)B.a.j(t,new A.a2(a7,"\u540c\u65f6\u542f\u7528\u4e86\u5b66\u751f\u7d2f\u8ba1\u8bfe\u65f6\u52a0\u4ef7\u548c\u5168\u804c\u85aa\u8d44\u8ba1\u7b97"))}else if(s)if(b7)B.a.j(a4.f,new A.a2(a7,"\u540c\u65f6\u542f\u7528\u4e86\u5b66\u751f\u7d2f\u8ba1\u8bfe\u65f6\u52a0\u4ef7\u548c\u8d85\u8bfe\u65f6\u5956\u52b1\uff0c\u6ca1\u6709\u5bf9\u5e94\u7684\u5355\u4e2a\u5b98\u65b9\u89c4\u5219\u5305"))
else{if(a4.gba()!=="inst-ruixue")B.a.j(a4.e,new A.a2("W_NOT_BUILTIN","\u8be5\u673a\u6784\u4e0d\u662f\u5185\u7f6e\u777f\u5b66\uff0c\u4f46\u914d\u7f6e\u4e86\u5b66\u751f\u7d2f\u8ba1\u8bfe\u65f6\u52a0\u4ef7\uff0c\u6309\u300c\u777f\u5b66\u300d\u5b98\u65b9\u89c4\u5219\u5305\u8f6c\u6362\uff0c\u8bf7\u786e\u8ba4"))
p="official.ruixue"}else if(a4.gba()==="inst-default")p=a8
else p=b7?a9:"official.grade-hourly"
t=p==null
o=!t
if(o&&q===a6&&a4.gba()!=="inst-default")B.a.j(a4.e,new A.a2("W_PARTTIME_AS_GENERIC","\u7528\u6237\u81ea\u5efa\u7684\u517c\u804c/\u5168\u804c\u5207\u6362\u578b\u673a\u6784\uff0c\u5168\u804c\u672a\u5f00\u542f\uff1a\u6309\u901a\u7528\u300c"+B.z.h(0,p).b+"\u300d\u89c4\u5219\u5305\u8f6c\u6362\uff1b\u5168\u804c\u7b97\u6cd5\u6ca1\u6709\u5b98\u65b9\u89c4\u5219\u5305\uff0c\u4ee5\u540e\u8981\u5f00\u542f\u5168\u804c\u65f6\u9700\u6682\u7559\u65e7\u7b97\u6cd5\u6216\u5236\u4f5c\u81ea\u5236\u89c4\u5219\u5305"))
n=a4.gba()
if(n==="inst-ruixue"&&!s&&o)B.a.j(a4.e,new A.a2(b0,"\u5185\u7f6e\u777f\u5b66\u7684\u7d2f\u8ba1\u8bfe\u65f6\u52a0\u4ef7\u89c4\u5219\u672a\u542f\u7528\uff0c\u65e7\u4ee3\u7801\u6309\u5e74\u7ea7\u65f6\u85aa\u8ba1\u85aa\uff0c\u6309\u901a\u7528\u89c4\u5219\u5305\u8f6c\u6362"))
A:{if("official.ruixue"===p){m="student_hour_bonus"
break A}if(a8===p){m=a6
break A}m=a5
break A}if(m!=null&&q.length!==0&&q!==m)B.a.j(a4.e,new A.a2(b0,"\u673a\u6784\u89c4\u5219\u7c7b\u578b\u4e3a\u300c"+q+"\u300d\uff0c\u4f46\u65e7\u4ee3\u7801\u5b9e\u9645\u6309"+B.z.h(0,p).b+"\u7684\u914d\u7f6e\u8ba1\u85aa\uff0c\u6309\u5b9e\u9645\u914d\u7f6e\u8f6c\u6362"))
l=B.c.bp(A.cw(b4.h(0,"name")))
k=B.aU.h(0,l)
if(k!=null&&k!==n){b4=u.N
j=A.j(["name",l,"institutionId",k,"message","\u673a\u6784\u540d\u79f0\u4e0e\u5b98\u65b9\u673a\u6784\u300c"+l+"\u300d\u76f8\u540c\uff0c\u53ef\u80fd\u5c31\u662f\u8be5\u5b98\u65b9\u673a\u6784\uff1b\u8fc1\u79fb\u65f6\u53ef\u8be2\u95ee\u662f\u5426\u5173\u8054\u5230\u5b98\u65b9\u673a\u6784\uff08\u5173\u8054\u540e\u6309\u5b98\u65b9\u673a\u6784\u7684\u89c4\u5219\u5305\u4e0e\u8bc4\u4ef7\u8eab\u4efd\uff09"],b4,b4)}else j=a5
i=a4.ds()
b4=u.d
h=A.e([],b4)
if(t)g=a5
else{m=B.z.h(0,p)
m.toString
g=m}m=g==null
if(!m&&!g.a){for(f=a4.d,e=f.length,d=g.b,c=u.N,b=u.X,a=0;a<f.length;f.length===e||(0,A.i)(f),++a){a0=f[a]
a1=a0.c
if(a1==null||a1.a.a)continue
B.a.j(h,A.j(["studentId",a0.a,"customHourlyRate",a1,"message","\u5b66\u751f\u6709\u81ea\u5b9a\u4e49\u65f6\u85aa "+a1.B()+" \u5143/\u5c0f\u65f6\uff0c\u300c"+d+"\u300d\u89c4\u5219\u5305\u4e0d\u4f7f\u7528\u81ea\u5b9a\u4e49\u65f6\u85aa\uff1b\u8bf7\u628a\u8be5\u751f\u5f52\u5230\u89c4\u5219\u652f\u6301\u81ea\u5b9a\u4e49\u65f6\u85aa\u7684\u673a\u6784\uff08\u4f8b\u5982\u901a\u7528\u300c\u5e74\u7ea7\u65f6\u85aa\u300d\uff09"],c,b))}f=h.length
if(f!==0)B.a.j(a4.e,new A.a2("W_NEEDS_RECLASSIFICATION",""+f+" \u540d\u5b66\u751f\u6709\u81ea\u5b9a\u4e49\u65f6\u85aa\uff0c\u9700\u8981\u5148\u5f52\u5230\u652f\u6301\u81ea\u5b9a\u4e49\u65f6\u85aa\u7684\u673a\u6784\u89c4\u5219"))}if(o){o=A.o(u.N,u.X)
o.i(0,"grades",i.a)
if(g.a)o.i(0,"customTrialDivisor",A.r(A.n(3),A.n(1)))
o.i(0,"noShowRate",A.r(A.n(50),A.n(1)))
f=$.G()
o.i(0,"trialNoShowRate",f)
o.i(0,"rewardNoShowRate",f)
switch(p){case"official.ruixue":b2.toString
o.u(0,a4.dU(b2))
break
case"official.wenxiaoxing-parttime":o.i(0,b1,b5)
o.u(0,a4.cn(b6))
break
case"official.grade-hourly-overtime":o.i(0,b1,!0)
o.u(0,a4.cn(b6))
break}a2=o}else a2=a5
o=t?"no_official_package":"converted"
m=m?a5:A.j(["id",p,"version",g.c,"name",g.b],u.N,u.u)
if(b8)f=a5
else f=b2.a&&b2.b.length!==0
if(b8)b8=a5
else b8=b2.a&&b2.c!=null
e=u.N
b8=A.j(["studentHourBonus",f===!0,"trialFlat",b8===!0,"fulltime",b3,"overtime",b7],e,u.y)
f=A.e([],b4)
for(d=a4.e,c=d.length,b=u.X,a=0;a<d.length;d.length===c||(0,A.i)(d),++a){a3=d[a]
f.push(A.j(["code",a3.a,"message",a3.b],e,b))}b4=A.e([],b4)
for(d=a4.f,c=d.length,a=0;a<d.length;d.length===c||(0,A.i)(d),++a){a3=d[a]
b4.push(A.j(["code",a3.a,"message",a3.b],e,b))}t=t?B.aG:B.p
return A.j(["institutionId",n,"legacyKind",r,"status",o,"package",m,"params",a2,"features",b8,"grades",i.b,"needsReclassification",h,"possibleOfficialMatch",j,"warnings",f,"reasons",b4,"options",t],e,b)},
ds(){var t,s,r,q,p,o,n,m,l,k,j,i,h,g,f,e,d="W_NEGATIVE",c="W_PRECISION",b=u.N,a=u.X,a0=A.o(b,a),a1=A.e([],u.d),a2=A.E(this.b,u.fU)
B.a.a6(a2,new A.fm())
for(t=a2.length,s=u.G,r=this.e,q=0;p=a2.length,q<p;a2.length===t||(0,A.i)(a2),++q){o=a2[q]
p=o.a
if(a0.C(p)){B.a.j(r,new A.a2("W_DUPLICATE_GRADE","\u5e74\u7ea7\u4ee3\u53f7\u300c"+p+"\u300d\u91cd\u590d\uff0c\u53ea\u4fdd\u7559\u7b2c\u4e00\u884c"))
continue}n=o.c
if(n==null||n.a.a){n=$.iy().h(0,p)
if(n==null)n=$.G()
B.a.j(r,new A.a2(d,"\u5e74\u7ea7\u300c"+p+"\u300d\u7684\u65f6\u85aa\u65e0\u6548\uff0c\u65e7\u4ee3\u7801\u6539\u7528\u515c\u5e95\u4ef7 "+n.B()))}m=o.d
if(m.a.a){l=$.ix()
m=A.r(n.a.l(0,l.b),n.b.l(0,l.a)).ah(2)
B.a.j(r,new A.a2(d,"\u5e74\u7ea7\u300c"+p+"\u300d\u7684\u8bd5\u542c\u4ef7\u4e3a\u8d1f\u6570\uff0c\u65e7\u4ee3\u7801\u6539\u7528\u65f6\u85aa\u7684\u4e09\u5206\u4e4b\u4e00 "+m.B()))}else{l=m.gaI()
if((l==null?99:l)>2)m=m.ah(2)}k=o.e
if(k==null)k=$.G()
l=k.a
if(l.a){k=$.G()
B.a.j(r,new A.a2(d,"\u5e74\u7ea7\u300c"+p+"\u300d\u7684\u8f6c\u5316\u5956\u52b1\u8bfe\u65f6\u4e3a\u8d1f\u6570\uff0c\u65e7\u4ee3\u7801\u4e0d\u53d1\u5956\u52b1\uff0c\u6309 0 \u8f6c\u6362"))}else{j=k.gaI()
if((j==null?99:j)>4){i=k.ah(4)
j=$.kl()
h=j.a
j=j.b
l=A.r(l.l(0,h),k.b.l(0,j)).ah(0)
j=A.r(i.a.l(0,h),i.b.l(0,j)).ah(0)
h=!1
g=l.a.n(0,j.a)
if(g===0)l=l.b.n(0,j.b)===0
else l=h
if(!l)B.a.j(r,new A.a2(c,"\u5e74\u7ea7\u300c"+p+"\u300d\u7684\u8f6c\u5316\u5956\u52b1\u8bfe\u65f6 "+k.B()+" \u8d85\u8fc7 4 \u4f4d\u5c0f\u6570\uff0c\u53d6\u6574\u540e\u5956\u52b1\u8bfe\u5206\u949f\u6570\u4f1a\u53d8\u5316\uff0c\u8bf7\u6838\u5bf9"))
k=i}}l=n.gaI()
if((l==null?99:l)>2)B.a.j(r,new A.a2(c,"\u5e74\u7ea7\u300c"+p+"\u300d\u7684\u6b63\u5f0f\u8bfe\u65f6\u85aa "+n.B()+" \u8d85\u8fc7 2 \u4f4d\u5c0f\u6570\uff0c\u5b98\u65b9\u89c4\u5219\u5305\u4e0d\u63a5\u53d7\uff0c\u8bf7\u6838\u5bf9"))
a0.i(0,p,A.j(["hourly",n,"trial",m,"rewardHours",k],b,s))
l=o.b
if(l.length===0)l=p
B.a.j(a1,A.j(["key",p,"label",l,"sortOrder",A.r(A.n(o.f),A.n(1)),"synthesized",!1],b,a))}f=p===0?0:B.a.gbd(a2).f
a2=A.E(this.c,b)
B.a.W(a2)
t=a2.length
q=0
for(;q<a2.length;a2.length===t||(0,A.i)(a2),++q){e=a2[q]
if(a0.C(e))continue
n=$.iy().h(0,e)
if(n==null)n=$.G()
p=$.ix()
a0.i(0,e,A.j(["hourly",n,"trial",A.r(n.a.l(0,p.b),n.b.l(0,p.a)).ah(2),"rewardHours",$.G()],b,s))
p=B.aS.h(0,e)
if(p==null)p=e;++f
B.a.j(a1,A.j(["key",e,"label",p,"sortOrder",A.r(A.n(f),A.n(1)),"synthesized",!0],b,a))
B.a.j(r,new A.a2("W_SYNTHESIZED_GRADE","\u5b66\u751f\u5e74\u7ea7\u300c"+e+"\u300d\u4e0d\u5728\u673a\u6784\u5e74\u7ea7\u8868\u4e2d\uff0c\u65e7\u4ee3\u7801\u6309\u515c\u5e95\u65f6\u85aa "+n.B()+" \u5143\u8ba1\u85aa\uff08\u8bd5\u542c\u4e3a\u5176\u4e09\u5206\u4e4b\u4e00\u3001\u65e0\u8f6c\u5316\u5956\u52b1\uff09\uff0c\u5df2\u8865\u5165\u5e74\u7ea7\u8868"))}return new A.fp(a0,a1)},
cn(a){var t,s=this.a,r=s.h(0,"overtime_bonus_per_hour"),q=$.G(),p=A.b_(r,q)
if(p.a.a){B.a.j(this.e,new A.a2("W_NEGATIVE","\u8d85\u8bfe\u65f6\u6bcf\u5c0f\u65f6\u52a0\u4ef7\u4e3a\u8d1f\u6570\uff0c\u5b98\u65b9\u89c4\u5219\u5305\u4e0d\u63a5\u53d7\uff0c\u6309 0 \u8f6c\u6362\uff0c\u8bf7\u6838\u5bf9"))
p=q}t=a==null?q:a
if(t.a.a)t=q
return A.j(["monthlyQuota",t,"overtimePerHour",p,"overtimeScope",A.cw(s.h(0,"overtime_bonus_scope"))==="all_hours"?"all_hours":"excess_only"],u.N,u.X)},
dU(a){var t,s,r,q,p,o,n,m,l,k,j,i=null,h=u.G,g=A.o(h,h)
for(h=a.b,t=h.length,s=0;r=h.length,s<r;h.length===t||(0,A.i)(h),++s){q=h[s]
r=q.a
p=g.h(0,r)
if(p==null)p=$.G()
o=q.b
n=o.b
m=p.b
g.i(0,r,A.r(p.a.l(0,n).H(0,o.a.l(0,m)),m.l(0,n)))}if(g.a<r)B.a.j(this.e,new A.a2("W_TIER_MERGED","\u7d2f\u8ba1\u8bfe\u65f6\u52a0\u4ef7\u6709\u95e8\u69db\u76f8\u540c\u7684\u6863\u4f4d\uff0c\u65e7\u4ee3\u7801\u53e0\u52a0\u8ba1\u7b97\uff0c\u5df2\u5408\u5e76\u4e3a\u4e00\u6863"))
h=g.$ti.k("O<1>")
l=A.E(new A.O(g,h),h.k("p.E"))
B.a.W(l)
k=a.c
h=A.e([],u.d7)
for(t=l.length,r=u.N,p=u.V,s=0;s<l.length;l.length===t||(0,A.i)(l),++s){j=l[s]
h.push(A.j(["from",j,"add",g.h(0,j)],r,p))}t=k==null
p=t?i:k.h(0,"newSignConverted")
if(p==null)p=A.r(A.n(80),A.n(1))
o=t?i:k.h(0,"newSignUnconverted")
if(o==null)o=A.r(A.n(30),A.n(1))
n=t?i:k.h(0,"expandConverted")
if(n==null)n=A.r(A.n(50),A.n(1))
m=t?i:k.h(0,"expandUnconverted")
if(m==null)m=A.r(A.n(30),A.n(1))
return A.j(["bonusTiers",h,"trialFlatEnabled",!t,"flatNewSignConverted",p,"flatNewSignUnconverted",o,"flatExpandConverted",n,"flatExpandUnconverted",m],r,u.X)}}
A.fl.prototype={
$2(a,b){var t=u.e_
return t.a(a).a.n(0,t.a(b).a)},
$S:41}
A.fm.prototype={
$2(a,b){var t=u.fU
return B.b.n(t.a(a).f,t.a(b).f)},
$S:42}
A.fp.prototype={}
A.du.prototype={}
A.aK.prototype={
gaQ(){var t=this,s=A.e([t.e],u.eX),r=t.r
if(r!=null)s.push(r)
r=t.x
if(r!=null)s.push(r)
r=t.y
if(r!=null)s.push(r)
return s},
ak(a){var t,s,r
for(t=this.gaQ(),s=t.length,r=0;r<t.length;t.length===s||(0,A.i)(t),++r)a.ak(t[r].b)}}
A.dE.prototype={}
A.dH.prototype={}
A.eQ.prototype={
$1(a){var t=this.a.h(0,a)
return t==null?A.f(this.b,a):t},
$S:1}
A.eJ.prototype={
e_(a,b){var t,s,r,q
for(t=this.a.a.at,s=t.length,r=0;r<s;++r){q=t[r]
if(q.a===a)return q}throw A.a(A.d("E_OBLIGATION_TEMPLATE","\u6743\u76ca\u6a21\u677f\u300c"+a+"\u300d\u4e0d\u5728\u672c\u89c4\u5219\u4fee\u8ba2\u4e2d\uff1b\u8bf7\u6309\u6743\u76ca\u7684\u521b\u5efa\u4fee\u8ba2\u5206\u7ec4\u5904\u7406",b,null))},
ep(c0){var t,s,r,q,p,o,n,m,l,k,j,i,h,g,f,e,d,c,b,a,a0,a1,a2,a3,a4,a5,a6,a7,a8,a9=this,b0="/input",b1="\u5ef6\u8fdf\u6743\u76ca\u8f93\u5165",b2="obligations",b3=null,b4="~0",b5="~1",b6="E_INPUT",b7="events",b8="\u4e1a\u52a1\u4e8b\u4ef6",b9=A.u(c0,b0,b1)
A.D(b9,B.du,b0,b1)
if(b9.h(0,b2)!=null){r=A.X(b9.h(0,b2),A.f(b0,b2),b2)
for(q=a9.b,p=0;p<r.length;++p){o=r[p]
n=A.h(b2,"~",b4)
m=A.h(n,"/",b5)
n=A.h(""+p,"~",b4)
l=A.lE(o,"/input/"+m+"/"+A.h(n,"/",b5),a9)
o=l.a
if(q.C(o))throw A.a(A.d(b6,"\u6743\u76ca\u300c"+o+"\u300d\u91cd\u590d",A.f(A.f(b0,b2),p),b3))
q.i(0,o,l)}}k=A.e([],u.b9)
if(b9.h(0,b7)!=null){r=A.X(b9.h(0,b7),A.f(b0,b7),b7)
for(p=0;p<r.length;++p){q=r[p]
o=A.h(b7,"~",b4)
m=A.h(o,"/",b5)
o=A.h(""+p,"~",b4)
o="/input/"+m+"/"+A.h(o,"/",b5)
j=A.u(q,o,b8)
A.D(j,B.cW,o,b8)
i=A.A(j,"type",o,b8)
if(!B.ad.t(0,i))A.K(A.d(b6,"\u4e8b\u4ef6\u7c7b\u578b\u300c"+i+"\u300d\u4e0d\u652f\u6301\uff1b\u53ef\u9009\uff1a"+B.ad.A(0,"\u3001"),A.f(o,"type"),b3))
h=A.F(j,"studentId",o,b8)
if(h==null&&i!=="source_deleted"&&i!=="rule_upgrade")A.K(A.d(b6,"\u300c"+i+"\u300d\u4e8b\u4ef6\u5fc5\u987b\u5e26 studentId",o,b3))
g=A.F(j,"sourceEventId",o,b8)
if(i==="source_deleted"&&g==null)A.K(A.d(b6,"source_deleted \u4e8b\u4ef6\u5fc5\u987b\u5e26 sourceEventId",o,b3))
q=A.A(j,"id",o,b8)
n=A.ip(j,o)
f=A.A(j,"date",o,b8)
e=A.h("date","~",b4)
m=A.h(e,"/",b5)
d=A.ap(f)
if(d==null)A.K(A.d("E_DATE","\u4e8b\u4ef6\u672c\u5730\u65e5\u671f\u300c"+f+"\u300d\u4e0d\u662f\u6709\u6548\u7684 YYYY-MM-DD \u65e5\u671f",o+"/"+m,b3))
B.a.j(k,new A.bf(q,i,n,d,o,j,h,A.F(j,"institutionId",o,b8),A.F(j,"revisionId",o,b8),g))}}B.a.a6(k,new A.eP())
for(p=1;q=k.length,p<q;++p){q=p-1
if(k[p].c.n(0,k[q].c)===0){o=k.length
if(!(p<o))return A.b(k,p)
n=k[p]
if(!(q<o))return A.b(k,q)
throw A.a(A.d(b6,"\u4e8b\u4ef6\u300c"+n.a+"\u300d\u4e0e\u300c"+k[q].a+"\u300d\u7684\u8ba1\u4ef7\u952e\u5b8c\u5168\u76f8\u540c",n.e,b3))}}for(c=0;c<k.length;k.length===q||(0,A.i)(k),++c){t=k[c]
try{a9.dM(t)}catch(b){q=A.aI(b)
if(q instanceof A.I){s=q
throw A.a(A.d(s.a,"\u4e8b\u4ef6\u300c"+t.a+"\u300d\uff1a"+s.b,s.c,s.d))}else throw b}}a=A.F(b9,"asOf",b0,b1)
if(a!=null)a9.cb(A.cL(a,A.f(b0,"asOf"),"\u65e5\u671f"),b3)
q=a9.b
o=A.v(q).k("ad<2>")
a0=A.E(new A.ad(q,o),o.k("p.E"))
B.a.a6(a0,A.io())
q=A.e([],u.d)
for(o=a0.length,n=u.N,f=u.X,c=0;e=a0.length,c<e;a0.length===o||(0,A.i)(a0),++c){a1=a0[c]
e=a1.r
e=A.j(["utc",e.a.c,"clock",e.b,"id",e.c],n,f)
a2=a1.w.p(0)
a3=a1.z
a4=a1.ch
a5=a1.CW
a6=a1.as
a7=a1.at
a7=a7==null?b3:a7.p(0)
a8=a1.ax
q.push(A.j(["id",a1.a,"templateId",a1.b,"sourceEventId",a1.c,"studentId",a1.d,"institutionId",a1.e,"revisionId",a1.f,"created",e,"createdDate",a2,"unit",a1.x,"total",a1.y,"remaining",a3,"installments",a1.Q,"redeemedCount",a4,"triggerCount",a5,"status",a6,"expiresOn",a7,"pricingVersion",a8.as,"redeemAs",a8.Q,"policies",a8.ay,"pricingContext",a1.ay,"redemptions",a1.cx],n,f))}o=A.o(n,u.h6)
for(a2=u.K,c=0;c<a0.length;a0.length===e||(0,A.i)(a0),++c){a1=a0[c]
o.i(0,a1.a,A.j(["status",a1.as,"remaining",a1.z,"redeemedCount",a1.ch,"triggerCount",a1.CW],n,a2))}return A.j(["obligations",q,"byId",o,"redemptions",a9.d,"actions",a9.c],n,f)},
b_(a){var t=this.b,s=A.v(t).k("ad<2>"),r=s.k("V<p.E>")
t=A.E(new A.V(new A.ad(t,s),s.k("z(p.E)").a(u.fS.a(a)),r),r.k("p.E"))
B.a.a6(t,A.io())
return t},
dM(b6){var t,s,r,q,p,o,n,m,l,k,j,i,h,g,f,e,d,c,b,a,a0,a1,a2,a3,a4,a5,a6,a7,a8,a9,b0,b1,b2=this,b3="cancelled",b4=b6.d,b5=b6.a
b2.cb(b4,b5)
t=b2.a
s=t.bV(b6.aU(t))
r=b6.b
switch(r){case"source_deleted":for(b4=b2.b_(new A.eL(b6)),b5=b4.length,q=0;q<b4.length;b4.length===b5||(0,A.i)(b4),++q)b2.bv(b4[q],b6,"onSourceDeleted","\u6765\u6e90\u4e8b\u4ef6\u5df2\u5220\u9664")
return
case"student_moved":for(b4=b2.b_(new A.eM(b6)),b5=b4.length,q=0;q<b4.length;b4.length===b5||(0,A.i)(b4),++q)b2.bv(b4[q],b6,"onStudentMoved","\u5b66\u751f\u5df2\u6362\u673a\u6784")
return
case"rule_upgrade":for(b4=b2.b_(new A.eN(b6)),b5=b4.length,q=0;q<b4.length;b4.length===b5||(0,A.i)(b4),++q)b2.bv(b4[q],b6,"onRuleUpgrade","\u89c4\u5219\u5df2\u5347\u7ea7")
return}for(p=t.a.at,o=p.length,n=u.N,m=u.X,l=u.fS,k=b2.b,j=A.v(k).k("ad<2>"),i=j.k("z(p.E)"),h=j.k("V<p.E>"),g=h.k("p.E"),q=0;f=p.length,q<f;p.length===o||(0,A.i)(p),++q){e=p[q]
if(e.r!==r)continue
f=A.E(new A.V(new A.ad(k,j),i.a(l.a(new A.eO(e,b6))),h),g)
B.a.a6(f,A.io())
d=f.length
c=e.x
b=e.w
a=b!=null
a0=e.ax
a1=e.z
a2=0
a3=0
for(;a3<f.length;f.length===d||(0,A.i)(f),++a3){a4=f[a3]
a5=b6.aU(t)
a6=A.aT(n,m)
a6.u(0,a5)
a6.u(0,A.j(["obligation.id",a4.a,"obligation.unit",a4.x,"obligation.total",a4.y,"obligation.remaining",a4.z,"obligation.createdDate",a4.w.p(0),"obligation.triggerCount",A.r(A.n(a4.CW),A.n(1)),"obligation.redeemedCount",A.r(A.n(a4.ch),A.n(1))],n,m))
s.saT(a6)
if(a0!=null&&a0.a.a7(s,"\u6743\u76ca\u7684 cancelWhen \u6761\u4ef6")){a4.as=b3
b2.aA(b6,a4,b3,"cancelWhen \u6761\u4ef6\u6210\u7acb")
continue}if(!(!a||b.a.a7(s,"\u6743\u76ca\u7684\u89e6\u53d1\u6761\u4ef6")))continue
if(++a4.CW>=c&&a2<a1){b2.cr(a4,e,b6);++a2}}}for(o=u.d,n=b6.r,m=b6.w,l=b6.x,j=b6.c,i=s.d,q=0;q<p.length;p.length===f||(0,A.i)(p),++q){e=p[q]
if(e.b!==r)continue
s.saT(b6.aU(t))
a7=e.c
if(a7!=null){h=a7.a
a8=h.a7(s,"\u6743\u76ca\u7684\u521b\u5efa\u6761\u4ef6")
if(i!=null)i.bf(h.a,a8)
if(!a8)continue}h=e.d.a
a9=h.a5(s,"\u6743\u76ca\u503c")
g=a9.a
if(g.a)throw A.a(s.F(h,"E_NEGATIVE","\u6743\u76ca\u503c\u4e0d\u80fd\u4e3a\u8d1f\u6570"))
h=g.n(0,$.Z())
if(h===0)continue
h=e.a
b0=h+":"+b5
if(k.C(b0))continue
g=e.at
g=g==null?null:A.ag(b4.gE()+g)
d=A.jP(b6.aU(t))
c=A.e([],o)
b1=new A.aD(b0,h,b5,n,m,l,j,b4,e.e,a9,a9,e.y,"active",g,e,d,0,0,c)
k.i(0,b0,b1)
b2.aA(b6,b1,"created",null)
if(e.f)b2.cr(b1,e,b6)}},
cr(a,b,c){var t,s,r,q,p,o,n,m=this,l=b.as,k=l==="origin",j=k?a.ay:A.jP(c.aU(m.a))
if(j==null)throw A.a(A.d("E_OBLIGATION_SNAPSHOT","\u6743\u76ca\u300c"+a.a+"\u300d\u6309\u521b\u5efa\u65f6\u89c4\u5219\u8ba1\u4ef7\uff08origin\uff09\uff0c\u4f46\u5feb\u7167\u4e2d\u6ca1\u6709\u521b\u5efa\u65f6\u7684\u5b66\u751f\u8ba1\u4ef7\u8d44\u6599\uff08pricingContext\uff09\uff0c\u65e0\u6cd5\u5151\u73b0",c.e,null))
t=a.Q
s=t-a.ch===1?a.z:a.y.aV(0,A.r(A.n(t),A.n(1)))
r=a.z.a2(0,s)
a.z=r;++a.ch
r=r.a.n(0,$.Z())
if(r===0)a.as="fulfilled"
else{r=m.a.e
if(r!=null)r.bW(a.b,"partial")}r=c.a
q=u.N
p=u.X
B.a.j(a.cx,A.j(["eventId",r,"installment",a.ch,"units",s,"settled",!1,"status","active"],q,p))
o=a.ch
n=k?a.f:c.x
B.a.j(m.d,A.j(["obligationId",a.a,"eventId",r,"installment",o,"of",t,"units",s,"unit",a.x,"redeemAs",b.Q,"pricingVersion",l,"pricingRevisionId",n,"pricingContext",j],q,p))
m.aA(c,a,"redeemed",null)},
bv(a,b,c,d){var t,s,r,q,p,o=this,n="cancelled",m=a.ax.ay,l=m.h(0,c)
l.toString
if(l==="keep"){o.aA(b,a,"kept",d)
return}a.as=n
o.aA(b,a,n,d)
if(c!=="onSourceDeleted")return
for(l=a.cx,t=l.length,s=0;s<l.length;l.length===t||(0,A.i)(l),++s){r=l[s]
if(!J.H(r.h(0,"status"),"active"))continue
q=J.H(r.h(0,"settled"),!0)
if(q&&m.h(0,"onSettled")==="keep"){o.aA(b,a,"kept_settled_redemption",A.l(r.h(0,"eventId")))
continue}r.i(0,"status",q?"reversed":"revoked")
p=q?"reverse_redemption":"revoke_redemption"
o.aA(b,a,p,A.l(r.h(0,"eventId")))}},
cb(a,b){var t,s,r,q,p,o,n,m
for(t=this.b_(new A.eK(a)),s=t.length,r=this.c,q=u.N,p=u.X,o=this.a.e,n=0;n<t.length;t.length===s||(0,A.i)(t),++n){m=t[n]
m.as="expired"
if(o!=null)o.bW(m.b,"expired")
B.a.j(r,A.j(["eventId",b,"obligationId",m.a,"action","expired","reason","\u5230\u671f\u4f5c\u5e9f\uff08\u5269\u4f59 "+m.z.B()+"\uff09"],q,p))}},
aA(a,b,c,d){var t=this.a.e
if(t!=null)t.bW(b.b,c)
t=A.o(u.N,u.X)
t.i(0,"eventId",a.a)
t.i(0,"obligationId",b.a)
t.i(0,"action",c)
if(d!=null)t.i(0,"reason",d)
B.a.j(this.c,t)}}
A.eP.prototype={
$2(a,b){var t=u.eS
return t.a(a).c.n(0,t.a(b).c)},
$S:43}
A.eL.prototype={
$1(a){var t
u.T.a(a)
if(a.c===this.a.y){t=a.as
t=t==="active"||t==="fulfilled"}else t=!1
return t},
$S:2}
A.eM.prototype={
$1(a){u.T.a(a)
return a.d==this.a.r&&a.as==="active"},
$S:2}
A.eN.prototype={
$1(a){var t
u.T.a(a)
if(a.as==="active"){t=this.a.w
t=t==null||a.e===t}else t=!1
return t},
$S:2}
A.eO.prototype={
$1(a){u.T.a(a)
return a.b===this.a.a&&a.d==this.b.r&&a.as==="active"},
$S:2}
A.eK.prototype={
$1(a){var t
u.T.a(a)
if(a.as==="active"){t=a.at
t=t!=null&&B.b.n(this.a.gE(),t.gE())>=0}else t=!1
return t},
$S:2}
A.bf.prototype={
aU(a){var t,s,r,q,p,o,n,m,l,k,j,i,h=this,g=null,f="lesson",e="student",d="grade",c=h.z
if(c!=null)return c
t=a.d
s=h.f
r=s.h(0,f)
q=s.h(0,e)
p=s.h(0,d)==null?g:A.u(s.h(0,d),A.f(h.e,d),"\u5e74\u7ea7")
o=u.f.b(q)?q.h(0,"gradeKey"):g
n=u.N
m=u.X
l=A.o(n,m)
l.i(0,"event.id",h.a)
l.i(0,"event.type",h.b)
l.i(0,"event.date",h.d.p(0))
if(r!=null){k=h.e
l.u(0,t.be(A.u(r,A.f(k,f),"\u8bfe\u6b21"),A.f(k,f)))}k=q==null?g:A.u(q,A.f(h.e,e),"\u5b66\u751f")
j=h.e
l.u(0,t.aW(k,A.f(j,e),h.r))
k=p==null
i=k?g:p.h(0,"key")
i=A.aO(i==null?o:i)
l.u(0,A.j(["grade.key",i,"grade.label",A.aO(k?g:p.h(0,"label"))],n,m))
l.u(0,t.bo(s.h(0,"trial"),A.f(j,"trial")))
l.i(0,"institution.id",h.w)
return h.z=l}}
A.ht.prototype={
$1(a){var t,s,r,q,p,o=A.o(u.N,u.X)
for(t=this.a,t=new A.a7(t,A.v(t).k("a7<1,2>")).gv(0),s="field."+a+".",r=s.length;t.m();){q=t.d
p=q.a
if(B.c.X(p,s))o.i(0,B.c.V(p,r),q.b)}return o},
$S:45}
A.aD.prototype={}
A.fs.prototype={
$1(a){var t=this.b,s=A.bA(this.a,a,t,"\u5df2\u6709\u6743\u76ca")
if(s==null||s.a.a)throw A.a(A.d("E_INPUT","\u5df2\u6709\u6743\u76ca\u7684 "+a+" \u5fc5\u987b\u662f\u975e\u8d1f\u6570\u5b57",A.f(t,a),null))
return s},
$S:46}
A.cZ.prototype={}
A.dN.prototype={}
A.dK.prototype={}
A.eW.prototype={}
A.eZ.prototype={
$1(a){return u.k.a(a).b===this.a.b},
$S:71}
A.f_.prototype={
$1(a){return u.R.a(a).b},
$S:48}
A.eX.prototype={
$1(a){return u.R.a(a).a==="replace"},
$S:49}
A.eY.prototype={
$1(a){return typeof a!="string"},
$S:4}
A.bQ.prototype={
aB(a,b,c){var t,s,r,q,p,o=this,n=null,m="E_PARAM_TYPE",l="E_PARAM_RANGE"
if(a==null)return n
t=o.a
if(B.H.t(0,t)){if(!(a instanceof A.k))throw A.a(A.d(m,c+"\u5e94\u4e3a"+A.l(B.x.h(0,t))+"\uff08\u6570\u5b57\uff09\uff0c\u5b9e\u9645\u662f"+A.aH(a),b,n))
s=o.b
if(s==null){t=B.O.h(0,t)
t.toString
s=t}r=a.gaI()
if(r==null||r>s)throw A.a(A.d("E_PARAM_PRECISION",c+"\u7684\u503c "+a.B()+" \u8d85\u8fc7\u58f0\u660e\u7cbe\u5ea6\uff08\u6700\u591a "+s+" \u4f4d\u5c0f\u6570\uff09",b,n))
t=o.c
if(t!=null&&a.n(0,t)<0)throw A.a(A.d(l,c+"\u7684\u503c "+a.B()+" \u5c0f\u4e8e\u4e0b\u9650 "+t.B(),b,n))
t=o.d
if(t!=null&&a.n(0,t)>0)throw A.a(A.d(l,c+"\u7684\u503c "+a.B()+" \u5927\u4e8e\u4e0a\u9650 "+t.B(),b,n))
return a}switch(t){case"bool":if(A.a5(a))return a
break
case"text":if(typeof a=="string")return a
break
case"enum":q=typeof a=="string"
if(q){p=o.e
p.toString
p=B.a.t(p,a)}else p=!1
if(p)return a
if(q){t=o.e
t.toString
throw A.a(A.d(m,c+"\u7684\u503c\u300c"+a+"\u300d\u4e0d\u5728\u9009\u9879 "+B.a.A(t,"\u3001")+" \u4e2d",b,n))}break
case"date":if(typeof a=="string"){A.cL(a,b,c)
return a}break}throw A.a(A.d(m,c+"\u5e94\u4e3a"+A.l(B.x.h(0,t))+"\uff0c\u5b9e\u9645\u662f"+A.aH(a),b,n))}}
A.bD.prototype={}
A.cU.prototype={
aB(a,b,c){var t=this,s="\u53c2\u6570\u300c"+t.a+"\u300d"
switch(t.c){case"grade_columns":return t.ee(a,b,c)
case"tiers":return A.jN(a,b,c,t.f,s)
default:return t.d.aB(a,b,s)}},
ee(a,a0,a1){var t,s,r,q,p,o,n,m,l,k,j,i,h,g,f,e,d=this.a,c=A.u(a,a0,"\u53c2\u6570\u300c"+d+"\u300d"),b=a1.e
if(c.gD(c)>b)throw A.a(A.d("E_LIMIT_GRADE_ROWS","\u5e74\u7ea7\u8868\u300c"+d+"\u300d\u6709 "+c.gD(c)+" \u884c\uff0c\u8d85\u8fc7\u4e0a\u9650 "+b+" \u884c",a0,null))
b=u.N
t=A.o(b,u.f)
for(s=c.gL(),s=s.gv(s),r=this.e,q=a0+"/",p=u.X;s.m();){o=s.gq()
n=o.a
m=A.h(n,"~","~0")
l=q+A.h(m,"/","~1")
m="\u5e74\u7ea7\u300c"+n
k=A.o(b,p)
for(o=A.u(o.b,l,m+"\u300d").gL(),o=o.gv(o),j=l+"/",m+="\u300d\u7684\u300c";o.m();){i=o.gq()
h=i.a
g=r.h(0,h)
if(g==null)throw A.a(A.d("E_PARAM_TYPE","\u5e74\u7ea7\u8868\u300c"+d+"\u300d\u6ca1\u6709\u58f0\u660e\u5217\u300c"+h+"\u300d\uff1b\u5df2\u58f0\u660e\uff1a"+r.gM().A(0,"\u3001"),A.f(l,h),null))
f=g.c
i=i.b
e=A.h(h,"~","~0")
k.i(0,h,f.aB(i,j+A.h(e,"/","~1"),m+g.b+"\u300d"))}t.i(0,n,k)}return new A.aA(t)}}
A.eV.prototype={}
A.cd.prototype={}
A.bN.prototype={
aj(){var t=this
return A.j(["key",t.a,"type",t.b,"start",t.c.p(0),"end",t.d.p(0),"timezone",t.e],u.N,u.X)}}
A.dJ.prototype={
cP(a,b,c,d){var t,s,r="E_PERIOD",q=b==null,p=a==null
if(q===p)throw A.a(A.d(r,"\u671f\u95f4\u8f93\u5165\u5fc5\u987b\u4e8c\u9009\u4e00\u7ed9\u51fa key \u6216 date",c,null))
if(!p)t=A.cL(a,A.f(c,"date"),"\u671f\u95f4\u65e5\u671f")
else{b.toString
t=this.de(b,A.f(c,"key"))}s=this.e5(t,d)
if(!q&&s.a!==b)throw A.a(A.d(r,"\u671f\u95f4\u952e\u300c"+b+"\u300d\u4e0e\u671f\u95f4\u8fb9\u754c\u4e0d\u5bf9\u9f50\uff0c\u5e94\u4e3a\u300c"+s.a+"\u300d",A.f(c,"key"),null))
return s},
e5(a,b){var t,s,r,q,p,o,n=this,m=n.a
switch(m){case"calendar_month":t=a.a
s=a.b
r=new A.a8(t,s,1)
return new A.bN(B.c.ac(B.b.p(t),4,"0")+"-"+B.c.ac(B.b.p(s),2,"0"),m,r,r.cD(1),b)
case"calendar_quarter":q=B.b.I(a.b-1,3)
t=a.a
r=new A.a8(t,q*3+1,1)
return new A.bN(""+t+"-Q"+(q+1),m,r,r.cD(3),b)
case"calendar_week":t=a.gcJ()
s=n.d
s.toString
p=B.b.U(t-s+7,7)
r=A.ag(a.gE()+-p)
return new A.bN("W"+r.p(0),m,r,A.ag(r.gE()+7),b)
case"fixed_cycle":o=a.a*12+a.b-1
t=n.bx(o)
if(B.b.n(a.gE(),t.gE())<0)--o
r=n.bx(o)
return new A.bN("C"+r.p(0),m,r,n.bx(o+1),b)
default:t=n.f
t.toString
r=A.ag(a.gE()+-(t-1))
return new A.bN("R"+t+":"+a.p(0),m,r,A.ag(a.gE()+1),b)}},
bx(a){var t=B.b.I(a,12),s=B.b.U(a,12)+1,r=A.eE(t,s),q=this.e
q.toString
if(!(q<=r))q=r
return new A.a8(t,s,q)},
de(a,b){var t,s,r,q,p=this,o=null,n=new A.eT(p,a,b),m=p.a
switch(m){case"calendar_month":t=A.a4("^(\\d{4})-(\\d{2})$",!0).aC(a)==null?o:A.ap(a+"-01")
if(t==null)throw A.a(n.$1("2026-11"))
return t
case"calendar_quarter":s=A.a4("^(\\d{4})-Q([1-4])$",!0).aC(a)
if(s==null)throw A.a(n.$1("2026-Q4"))
n=s.b
if(1>=n.length)return A.b(n,1)
m=n[1]
m.toString
m=A.aF(m,o,o)
if(2>=n.length)return A.b(n,2)
n=n[2]
n.toString
return new A.a8(m,(A.aF(n,o,o)-1)*3+1,1)
case"calendar_week":case"fixed_cycle":r=m==="calendar_week"?"W":"C"
t=B.c.X(a,r)?A.ap(B.c.V(a,1)):o
if(t==null)throw A.a(n.$1(r+"2026-11-02"))
return t
default:s=A.a4("^R(\\d+):(.+)$",!0).aC(a)
m=s==null
if(m)t=o
else{q=s.b
if(2>=q.length)return A.b(q,2)
q=q[2]
q.toString
t=A.ap(q)}q=!0
if(!m)if(t!=null){m=s.b
if(1>=m.length)return A.b(m,1)
m=m[1]
m.toString
m=A.aF(m,o,o)!==p.f}else m=q
else m=q
if(m)throw A.a(n.$1("R"+A.l(p.f)+":2026-11-15"))
return t}}}
A.eU.prototype={
$1(a){if(this.b.C(a))throw A.a(A.d("E_SCHEMA","\u300c"+a+"\u300d\u53ea\u9002\u7528\u4e8e\u5bf9\u5e94\u7684\u671f\u95f4\u7c7b\u578b\uff0c\u4e0d\u80fd\u7528\u4e8e "+this.a.a,A.f(this.c,a),null))},
$S:50}
A.eT.prototype={
$1(a){return A.d("E_PERIOD","\u671f\u95f4\u952e\u300c"+this.b+"\u300d\u683c\u5f0f\u4e0d\u6b63\u786e\uff0c"+this.a.a+" \u7684\u671f\u95f4\u952e\u5f62\u5982 "+a,this.c,null)},
$S:9}
A.k.prototype={
H(a,b){var t=b.b,s=this.b
return A.r(this.a.l(0,t).H(0,b.a.l(0,s)),s.l(0,t))},
a2(a,b){var t=b.b,s=this.b
return A.r(this.a.l(0,t).a2(0,b.a.l(0,s)),s.l(0,t))},
l(a,b){return A.r(this.a.l(0,b.a),this.b.l(0,b.b))},
aV(a,b){return A.r(this.a.l(0,b.b),this.b.l(0,b.a))},
n(a,b){u.G.a(b)
return this.a.l(0,b.b).n(0,b.a.l(0,this.b))},
N(a,b){var t,s
if(b==null)return!1
t=!1
if(b instanceof A.k){s=this.a.n(0,b.a)
if(s===0)t=this.b.n(0,b.b)===0}return t},
gS(a){return A.eI(this.a,this.b,B.o,B.o)},
ah(a){var t=A.n(10).au(a),s=this.a.l(0,t),r=this.b,q=s.al(0,r),p=s.cM(0,r)
if(p.a)p=p.J(0)
if(p.l(0,$.hC()).n(0,r)>=0)q=q.H(0,s.a?$.a9().J(0):$.a9())
return A.r(q,t)},
cQ(){var t=this.ah(2)
return t.a.l(0,A.n(100).al(0,t.b))},
gaI(){var t,s,r,q=this.b,p=$.hC(),o=A.n(5),n=p.c===0,m=0
for(;;){t=q.U(0,p)
s=$.Z()
t=t.n(0,s)
if(!(t===0))break
if(n)A.K(B.m)
q=q.aO(p);++m}n=o.c===0
r=0
for(;;){t=q.U(0,o).n(0,s)
if(!(t===0))break
if(n)A.K(B.m)
q=q.aO(o);++r}n=q.n(0,$.a9())
if(n!==0)return null
return m>r?m:r},
ai(a){var t,s,r,q,p=this.a,o=p.l(0,A.n(10).au(a)),n=this.b,m=o.cM(0,n).n(0,$.Z())
if(m!==0)throw A.a(A.j0(this.p(0)+" cannot be written with "+a+" decimals"))
t=o.al(0,n)
s=B.c.ac((t.a?t.J(0):t).p(0),a+1,"0")
n=s.length-a
r=B.c.a8(s,0,n)
q=B.c.V(s,n)
n=(p.a?"-":"")+r
return a===0?n:n+"."+q},
B(){var t=this,s=t.gaI()
if(s==null)return t.a.p(0)+"/"+t.b.p(0)
return t.ai(s)},
bY(){var t,s=this.b.n(0,$.a9())
if(s!==0)return null
s=this.a
t=s.a?s.J(0):s
if(t.n(0,A.n(9007199254740991))>0)return null
return s.aN(0)},
p(a){return this.B()},
$ia3:1}
A.e_.prototype={
bQ(a,b){var t=this.b
if(t.length<5)B.a.j(t,A.d("E_SEMANTIC","\u5e73\u53f0\u8bed\u4e49\u6d4b\u8bd5\u300c"+A.l(B.f.h(0,this.a))+"\u300d\u672a\u901a\u8fc7\uff1a"+a,b,null))},
b8(a){return this.bQ(a,"")},
br(a,b){var t,s,r;++this.d
t=b.a+" "+B.c.cO(b.b,A.a4("^(\u8bfe\u6b21|\u4e8b\u4ef6)\u300c[^\u300d]*\u300d\uff1a",!0),"")
s=this.f
r=s.h(0,t)
s.i(0,t,(r==null?0:r)+1)},
gcH(){if(this.e){var t=this.d
t=t>0&&t*100>20*(this.c+t)}else t=!1
return t},
cI(){var t,s,r,q,p,o,n,m,l,k=this
if(k.b.length!==0||!k.gcH())return null
t=k.c+k.d
s=k.f
r=A.v(s).k("a7<1,2>")
q=A.E(new A.a7(s,r),r.k("p.E"))
B.a.a6(q,new A.fj())
s=B.f.h(0,k.a)
r=k.d
p=B.b.al(r*100,t)
o=A.e([],u.s)
for(n=A.d1(q,0,A.e9(5,"count",u.S),A.J(q).c),m=n.$ti,n=new A.au(n,n.gD(0),m.k("au<a0.E>")),m=m.k("a0.E");n.m();){l=n.d
if(l==null)l=m.a(l)
o.push(l.a+"\uff08"+l.b+" \u6b21\uff09")}return A.d("E_SEMANTIC_COVERAGE","\u5e73\u53f0\u8bed\u4e49\u6d4b\u8bd5\u300c"+A.l(s)+"\u300d\u6709 "+r+"/"+t+" \u4e2a\u573a\u666f\uff08"+p+"%\uff09\u56e0\u7f3a\u5c11\u6570\u636e\u88ab\u8df3\u8fc7\uff0c\u8d85\u8fc7\u4e0a\u9650 20%\uff0c\u7ed3\u8bba\u4e0d\u53ef\u9760\u3002\u8bf7\u5728 semanticParams \u4e2d\u63d0\u4f9b\u5b8c\u6574\u3001\u6709\u4ee3\u8868\u6027\u7684\u53c2\u6570\uff08\u5e74\u7ea7\u8868\u6bcf\u4e2a\u5e74\u7ea7\u7684\u6bcf\u4e00\u5217\u3001\u6863\u4f4d\u7b49\u90fd\u8981\u586b\u5199\uff09\u3002\u8df3\u8fc7\u539f\u56e0\uff1a"+B.a.A(o,"\uff1b"),"/semanticParams",null)},
aj(){var t,s,r,q,p,o,n,m,l,k,j=this,i=j.a,h=B.f.h(0,i),g=j.b
if(g.length!==0)t="failed"
else if(j.gcH())t="inconclusive"
else t=!j.e||j.c===0?"not_applicable":"passed"
s=j.c
r=j.d
q=A.e([],u.d)
for(p=g.length,o=u.N,n=u.X,m=0;m<g.length;g.length===p||(0,A.i)(g),++m){l=g[m]
q.push(A.j(["code",l.a,"message",l.b,"path",l.c,"via",l.d,"aiText",l.gaf()],o,n))}k=j.cI()
if(k!=null)q.push(k.aj())
return A.j(["id",i,"title",h,"status",t,"scenarios",s,"skipped",r,"failures",q],o,n)}}
A.fj.prototype={
$2(a,b){var t,s=u.cK
s.a(a)
s.a(b)
s=b.b
t=a.b
return s!==t?B.b.n(s,t):B.c.n(a.a,b.a)},
$S:51}
A.ft.prototype={
gar(){var t=this.b
return t===$?this.b=this.a.a:t},
gaD(){var t,s=this,r=s.d
if(r===$){t=s.dr()
s.d!==$&&A.cA()
s.d=t
r=t}return r},
gcL(){var t,s=this,r=s.e
if(r===$){t=s.dN()
s.e!==$&&A.cA()
s.e=t
r=t}return r},
gaS(){var t,s,r=this,q=r.r
if(q===$){t=r.gar().ay
s=t==null||t.b==="account_frozen"?"Asia/Shanghai":t.b
r.r!==$&&A.cA()
q=r.r=s}return q},
aM(){var t,s,r,q,p,o,n,m,l,k,j,i,h=this,g=h.c
g.h(0,"non_negative_base").e=!0
g.h(0,"no_runtime_faults").e=!0
h.dX()
h.d5()
h.dJ()
h.dI()
h.dQ()
h.dv()
t=u.d
s=A.e([],t)
for(r=A.v(g).k("P<2>"),q=new A.P(g,g.r,g.e,r);q.m();)s.push(q.d.aj())
q=A.e([],t)
for(g=new A.P(g,g.r,g.e,r),r=u.N,p=u.X;g.m();){o=g.d
n=A.e([],t)
for(m=o.b,l=m.length,k=0;k<m.length;m.length===l||(0,A.i)(m),++k){j=m[k]
n.push(A.j(["code",j.a,"message",j.b,"path",j.c,"via",j.d,"aiText",j.gaf()],r,p))}i=o.cI()
if(i!=null)n.push(A.j(["code",i.a,"message",i.b,"path",i.c,"via",i.d,"aiText",i.gaf()],r,p))
B.a.u(q,n)}return A.j(["version","ttm-semantic-suite@2","passed",q.length===0,"checks",s,"errors",q],r,p)},
a3(a,b,c,d){var t,s,r,q,p,o,n="non_negative_base",m="no_runtime_faults"
d.k("0()").a(c)
q=this.c
p=q.h(0,a)
p.toString
t=p
try{s=c.$0()
t.c=t.c+1;++q.h(0,n).c;++q.h(0,m).c
return s}catch(o){p=A.aI(o)
if(p instanceof A.I){r=p
if(r.a==="E_NEGATIVE"){q=q.h(0,n)
q.e=!0;++q.c
q.bQ(b+"\uff1a"+r.b,r.c)}else if(B.df.t(0,r.a)){q=q.h(0,m)
q.e=!0;++q.c
q.bQ(b+"\uff1a"+r.a+" "+r.b,r.c)}else{J.kA(t,r)
if(t.a!==n)q.h(0,n).br(0,r)
if(t.a!==m)q.h(0,m).br(0,r)}return null}else throw o}},
dr(){var t,s,r,q,p=A.a_(u.N)
for(t=this.a.b.a,t=new A.P(t,t.r,t.e,A.v(t).k("P<2>"));t.m();){s=t.d
if(s instanceof A.aA){r=s.b
p.u(0,new A.O(r,A.v(r).k("O<1>")))}}q=A.E(p,p.$ti.c)
B.a.W(q)
return q.length===0?B.aH:A.d1(q,0,A.e9(4,"count",u.S),A.J(q).c).bn(0)},
cs(){return new A.bk(this.dT(),u.b7)},
dT(){var t=this
return function(){var s=0,r=1,q=[],p,o,n,m,l,k,j,i,h,g,f
return function $async$cs(a,b,c){if(b===1){q.push(c)
s=r}for(;;)switch(s){case 0:g=t.gar()
f=g.b
s=2
return a.bO(new A.ad(f,A.v(f).k("ad<2>")))
case 2:f=g.as.gaq(),f=f.gv(f)
case 3:if(!f.m()){s=4
break}p=f.gq().b,o=p.length,n=0
case 5:if(!(n<p.length)){s=7
break}m=p[n].gaQ()
l=A.J(m)
s=8
return a.bO(new A.R(m,l.k("B(1)").a(new A.fL()),l.k("R<1,B>")))
case 8:case 6:p.length===o||(0,A.i)(p),++n
s=5
break
case 7:s=3
break
case 4:f=g.at,p=f.length,n=0
case 9:if(!(n<f.length)){s=11
break}k=f[n]
o=[k.c,k.d,k.w,k.ax],j=0
case 12:if(!(j<4)){s=14
break}i=o[j]
s=i!=null?15:16
break
case 15:s=17
return a.b=i.a,1
case 17:case 16:case 13:++j
s=12
break
case 14:case 10:f.length===p||(0,A.i)(f),++n
s=9
break
case 11:h=g.ax
s=h!=null?18:19
break
case 18:g=h.c,f=g.length,n=0
case 20:if(!(n<g.length)){s=22
break}s=23
return a.b=g[n].a.a,1
case 23:case 21:g.length===f||(0,A.i)(g),++n
s=20
break
case 22:g=h.b,f=g.length,n=0
case 24:if(!(n<g.length)){s=26
break}p=g[n].gaQ()
o=A.J(p)
s=27
return a.bO(new A.R(p,o.k("B(1)").a(new A.fM()),o.k("R<1,B>")))
case 27:case 25:g.length===f||(0,A.i)(g),++n
s=24
break
case 26:case 19:return 0
case 1:return a.c=q.at(-1),3}}}},
bu(){return new A.bk(this.d2(),u.b7)},
d2(){var t=this
return function(){var s=0,r=2,q=[],p,o
return function $async$bu(a,b,c){if(b===1){q.push(c)
s=r}for(;;)switch(s){case 0:o=A.E(t.cs(),u.U)
case 3:if(!(o.length!==0)){s=4
break}if(0<0||0>=o.length){A.b(o,-1)
s=1
break}p=o.pop()
s=5
return a.b=p,1
case 5:if(!(p instanceof A.ba))B.a.u(o,p.c)
s=3
break
case 4:case 1:return 0
case 2:return a.c=q.at(-1),3}}}},
dN(){var t,s,r,q=A.a_(u.N)
for(t=this.bu(),s=t.$ti,t=new A.aN(t.a(),s.k("aN<1>")),s=s.c;t.m();){r=t.b
if(r==null)r=s.a(r)
if(r instanceof A.ar&&!r.f)q.j(0,r.e)}return q},
ct(a,b,c,d,e,f,g,h,i){var t=u.N,s=u.X,r=A.o(t,s),q=u.K,p=A.o(t,q)
p.i(0,"id","semantic-lesson")
p.i(0,"type",i)
p.i(0,"noShow",d)
p.i(0,"minutes",A.r(A.n(c),A.n(1)))
if(g!=null)p.i(0,"rewardHours",g)
p.i(0,"date","2026-11-02")
p.i(0,"utc","2026-11-02T02:00:00Z")
p.i(0,"timezone",this.gaS())
r.i(0,"lesson",p)
q=A.o(t,q)
q.i(0,"id","semantic-student")
if(f!=null)q.i(0,"customHourlyRate",f)
q.i(0,"priorRegularHours",e)
q.i(0,"priorRegularHoursHere",e)
q.i(0,"priorRegularHoursGroup",e)
r.i(0,"student",q)
if(b!=null)r.i(0,"grade",A.j(["key",b],t,t))
if(h!=null)r.i(0,"trial",A.j(["kind",h,"converted",a],t,s))
r.i(0,"institution",A.j(["id","semantic-institution"],t,t))
return r},
dW(a,b,c,d,e,f,g,h){return this.ct(a,b,c,!1,d,e,f,g,h)},
dX(){var t,s,r,q,p,o,n,m,l,k,j,i,h,g,f,e,d,c,b,a,a0,a1,a2,a3,a4,a5,a6,a7,a8,a9,b0,b1,b2,b3,b4,b5,b6,b7,b8,b9,c0,c1,c2=this,c3="conversion_reward",c4="session_monotonic_duration",c5="no_show_not_above_normal",c6="deterministic",c7="total",c8="E_SEMANTIC",c9=c2.gar().as
if(c9.ga0(c9))return
t=A.e([],u.s)
if(c9.C("regular"))t.push("regular")
if(c9.C("trial"))t.push("trial")
if(c9.C("conversionReward"))t.push(c3)
s=c9.C("noShow")
r=c2.c
r.h(0,c4).e=t.length!==0
r.h(0,c5).e=s
r.h(0,c6).e=!0
q=$.G()
p=[null,q,A.r(A.n(100),A.n(1))]
o=c2.f
if(o===$){n=c2.gcL().aa(0,B.I.gb7(B.I))
c2.f!==$&&A.cA()
c2.f=n
o=n}m=u._
l=o?A.e([q,A.r(A.n(20),A.n(1)),A.r(A.n(100),A.n(1))],m):A.e([q],m)
for(q=t.length,m=u.f,k=u.N,j=!1,i=0;i<t.length;t.length===q||(0,A.i)(t),++i){h=t[i]
g=h==="trial"?B.ax:B.aw
for(f=c2.gaD(),e=f.length,d=g.length,c=h===c3,b=0;b<f.length;f.length===e||(0,A.i)(f),++b){a=f[b]
for(a0=0;a0<3;++a0){a1=p[a0]
for(a2=l.length,a3=0;a3<l.length;l.length===a2||(0,A.i)(l),++a3){a4=l[a3]
for(a5=0;a5<d;++a5){a6=g[a5]
a7=a6.a
a8=a6.b
for(a9=null,b0="",b1=1;b1<=4;++b1){a6=c?60:30*b1
b2=c2.dW(a8,a,a6,a4,a1,c?A.r(A.n(b1),A.n(2)):null,a7,h)
b3=new A.al("")
A.aQ(b3,b2)
a6=b3.a
n=c2.a3(c4,"\u573a\u666f\u8f93\u5165 "+(a6.charCodeAt(0)==0?a6:a6),new A.fN(c2,b2),m)
if(n==null)continue
a6=A.aW(A.w(n.h(0,c7)))
a6.toString
if(!j){b3=new A.al("")
A.aQ(b3,b2)
b4=b3.a
b5=c2.a3(c6,"\u573a\u666f\u8f93\u5165 "+(b4.charCodeAt(0)==0?b4:b4),new A.fO(c2,b2),m)
if(b5!=null){b3=new A.al("")
A.aQ(b3,b5)
b4=b3.a
b3=new A.al("")
A.aQ(b3,n)
b6=b3.a
b6=(b4.charCodeAt(0)==0?b4:b4)!==(b6.charCodeAt(0)==0?b6:b6)
b4=b6}else b4=!1
if(b4){b4=r.h(0,c6)
b4.toString
b3=new A.al("")
A.aQ(b3,b2)
b6=b3.a
b7=b4.b
if(b7.length<5){b4=B.f.h(0,b4.a)
n=A.b7(B.h,!1,k)
n.$flags=3
B.a.j(b7,new A.I(c8,"\u5e73\u53f0\u8bed\u4e49\u6d4b\u8bd5\u300c"+A.l(b4)+"\u300d\u672a\u901a\u8fc7\uff1a"+("\u540c\u4e00\u8f93\u5165\u4e24\u6b21\u8ba1\u7b97\u7ed3\u679c\u4e0d\u540c\uff1b"+("\u573a\u666f\u8f93\u5165 "+(b6.charCodeAt(0)==0?b6:b6))),"",n))}}j=!0}if(a9!=null&&a6.a.l(0,a9.b).n(0,a9.a.l(0,a6.b))<0){b4=r.h(0,c4)
b4.toString
b6=a9.B()
b3=new A.al("")
A.aQ(b3,b2)
b7=b3.a
b8=a6.B()
b9=b4.b
if(b9.length<5){b4=B.f.h(0,b4.a)
n=A.b7(B.h,!1,k)
n.$flags=3
B.a.j(b9,new A.I(c8,"\u5e73\u53f0\u8bed\u4e49\u6d4b\u8bd5\u300c"+A.l(b4)+"\u300d\u672a\u901a\u8fc7\uff1a"+("\u65f6\u957f\u66f4\u957f\u7684\u8bfe\u91d1\u989d\u53cd\u800c\u66f4\u5c11\uff1a"+b0+" \u4e3a "+b6+" \u5143\uff0c"+("\u573a\u666f\u8f93\u5165 "+(b7.charCodeAt(0)==0?b7:b7))+" \u4e3a "+b8+" \u5143"),"",n))}}b3=new A.al("")
A.aQ(b3,b2)
b4=b3.a
b0="\u573a\u666f\u8f93\u5165 "+(b4.charCodeAt(0)==0?b4:b4)
if(s){b4=c?60:30*b1
c0=c2.ct(a8,a,b4,!0,a4,a1,c?A.r(A.n(b1),A.n(2)):null,a7,h)
b3=new A.al("")
A.aQ(b3,c0)
b4=b3.a
c1=c2.a3(c5,"\u573a\u666f\u8f93\u5165 "+(b4.charCodeAt(0)==0?b4:b4),new A.fP(c2,c0),m)
if(c1!=null){b4=A.aW(A.w(c1.h(0,c7)))
b4=b4.a.l(0,a6.b).n(0,a6.a.l(0,b4.b))>0}else b4=!1
if(b4){b4=r.h(0,c5)
b4.toString
b6=A.aW(A.w(c1.h(0,c7))).B()
b7=a6.B()
b3=new A.al("")
A.aQ(b3,c0)
b8=b3.a
b9=b4.b
if(b9.length<5){b4=B.f.h(0,b4.a)
n=A.b7(B.h,!1,k)
n.$flags=3
B.a.j(b9,new A.I(c8,"\u5e73\u53f0\u8bed\u4e49\u6d4b\u8bd5\u300c"+A.l(b4)+"\u300d\u672a\u901a\u8fc7\uff1a"+("\u9e3d\u5b50\u8bfe "+b6+" \u5143\u9ad8\u4e8e\u6b63\u5e38\u4e0a\u8bfe\u7684 "+b7+" \u5143\uff1b"+("\u573a\u666f\u8f93\u5165 "+(b8.charCodeAt(0)==0?b8:b8))),"",n))}}}a9=a6}}}}}}},
c2(a,b,c){return A.j(["id",a,"studentId",b,"type","regular","minutes",A.r(A.n(90),A.n(1)),"date",B.c.a8(c,0,10),"utc",c],u.N,u.X)},
d5(){var t,s,r,q,p,o,n,m,l,k,j,i,h,g,f,e,d,c,b=this,a="2026-11-06T02:00:00Z",a0="deterministic",a1="byLesson",a2="same_instant_consistency"
if(!b.gar().as.C("regular"))return
t=B.a.gap(b.gaD())
s=u.N
r=A.o(s,u.L)
for(q=t!=null,p=0;p<2;++p){o=B.aJ[p]
n=A.o(s,s)
if(q)n.i(0,"gradeKey",t)
r.i(0,o,n)}q=u.d
n=A.e([],q)
for(m=u.X,l=2;l<=5;++l){k=""+l
j="2026-11-0"+k
i=j+"T02:00:00Z"
j+="T03:00:00Z"
B.a.u(n,A.e([A.j(["id","a"+k,"studentId","s1","type","regular","minutes",A.r(A.n(90),A.n(1)),"date",B.c.a8(i,0,10),"utc",i],s,m),A.j(["id","b"+k,"studentId","s2","type","regular","minutes",A.r(A.n(90),A.n(1)),"date",B.c.a8(j,0,10),"utc",j],s,m)],q))}n.push(b.c2("a6","s1",a))
n.push(b.c2("a7","s1",a))
h=new A.fx(r)
r=u.f
g=b.a3(a0,"\u6279\u91cf\u8bfe\u6b21\uff0810 \u8282\uff0c\u4e24\u540d\u5b66\u751f\uff09",new A.fu(b,h,n),r)
if(g==null)return
f=b.a3(a0,"\u6279\u91cf\u8bfe\u6b21\u5012\u5e8f",new A.fv(b,h,n),r)
if(f!=null&&A.N(g.h(0,a1))!==A.N(f.h(0,a1))){k=b.c.h(0,a0)
k.toString
k.b8("\u8bfe\u6b21\u6362\u987a\u5e8f\u540e\u5355\u8282\u91d1\u989d\u4e0d\u540c\uff1a\u539f\u987a\u5e8f "+A.N(g.h(0,a1))+"\uff0c\u5012\u5e8f "+A.N(f.h(0,a1)))}if(b.gcL().t(0,"lesson.utc"))return
e=b.c.h(0,a2)
e.e=!0
q=A.e([],q)
for(k=n.length,p=0;p<n.length;n.length===k||(0,A.i)(n),++p){d=n[p]
if(J.H(d.h(0,"id"),"a7")){j=A.aT(s,m)
j.u(0,d)
j.i(0,"utc","2026-11-06T02:01:00Z")}else j=d
q.push(j)}c=b.a3(a2,"\u540c\u4e00\u65f6\u523b\u6539\u4e3a\u76f8\u9694\u4e00\u5206\u949f",new A.fw(b,h,q),r)
if(c!=null&&A.N(g.h(0,a1))!==A.N(c.h(0,a1)))e.b8("\u5b66\u751f s1 \u7684\u8bfe a6\u3001a7 \u540c\u5728 2026-11-06T02:00:00Z \u5f00\u59cb\u65f6\uff0c\u5355\u8282\u91d1\u989d\u4e3a "+A.N(g.h(0,a1))+"\uff1b\u628a a7 \u63a8\u540e\u4e00\u5206\u949f\uff08\u5148\u540e\u987a\u5e8f\u4e0d\u53d8\uff09\u540e\u4e3a "+A.N(c.h(0,a1)))},
aH(a){var t=u.N
return this.a.bj(A.j(["date",a,"timezone",this.gaS()],t,t))},
dJ(){var t,s,r,q,p,o,n,m,l,k,j,i,h,g,f=this,e="period_partition",d="lessonCount",c={},b=f.gar(),a=b.ay
if(a==null)return
t=f.c.h(0,e)
t.e=!0
s=c.a=B.aL
for(r=u.u,q=t.b,p=u.N,o=t.a;B.b.n(B.aM.gE(),s.gE())>=0;s=j){n=c.a.p(0)
m=f.a3(e,"\u65e5\u671f "+n,new A.fD(c,f,n,a),r)
if(m!=null)if(q.length<5){s=B.f.h(0,o)
l=A.b7(B.h,!1,p)
l.$flags=3
B.a.j(q,new A.I("E_SEMANTIC","\u5e73\u53f0\u8bed\u4e49\u6d4b\u8bd5\u300c"+A.l(s)+"\u300d\u672a\u901a\u8fc7\uff1a"+m,"",l))}s=c.a
k=s.c>=26?1:5
j=A.ag(s.gE()+k)
c.a=j}if(b.ax==null)return
i=f.aH("2026-11-15")
b=A.ap(A.w(i.h(0,"start")))
b.toString
s=A.ap(A.w(i.h(0,"end")))
s.toString
r=A.e([],u.d)
for(b=[new A.aa("before",A.ag(b.gE()+-1)),new A.aa("first",b),new A.aa("last",A.ag(s.gE()+-1)),new A.aa("after",s)],s=u.X,h=0;h<4;++h){q=b[h]
n=q.b
o=A.o(p,s)
o.i(0,"id",q.a)
o.i(0,"studentId","s1")
o.i(0,"type","regular")
o.i(0,"minutes",A.r(A.n(60),A.n(1)))
o.i(0,"date",n.p(0))
o.i(0,"utc",n.p(0)+"T02:00:00Z")
q=f.gaD()
if(B.a.gap(q)!=null)o.i(0,"gradeKey",B.a.gap(q))
r.push(o)}b=u.f
l=f.a3(e,"\u671f\u95f4\u8fb9\u754c",new A.fE(f,A.j(["period",A.j(["key",i.h(0,"key")],p,s),"timezone",f.gaS(),"lessons",r],p,u.K)),b)
if(l==null)return
g=b.a(l.h(0,"period"))
b=u.s
s=A.e([],b)
for(r=u.W.a(g.h(0,"excludedLessonIds")),q=r.length,h=0;h<r.length;r.length===q||(0,A.i)(r),++h)s.push(A.w(r[h]))
B.a.W(s)
if(!J.H(g.h(0,d),2)||A.N(s)!==A.N(A.e(["after","before"],b)))t.b8("\u671f\u95f4 "+A.l(i.h(0,"key"))+" \u5e94\u8ba1\u5165\u7b2c\u4e00\u5929\u548c\u6700\u540e\u4e00\u5929\u7684\u8bfe\u3001\u6392\u9664\u524d\u4e00\u5929\u548c\u7ed3\u675f\u65e5\u7684\u8bfe\uff0c\u5b9e\u9645\u8ba1\u5165 "+A.l(g.h(0,d))+" \u8282\uff0c\u6392\u9664 "+A.N(s))},
e1(){var t,s,r,q,p,o,n,m,l,k,j=u.G,i=A.a_(j),h=new A.fQ(i)
for(t=this.a.b.a,t=new A.P(t,t.r,t.e,A.v(t).k("P<2>"));t.m();){s=t.d
if(s instanceof A.ae)h.$1(s)}for(t=this.bu(),r=t.$ti,t=new A.aN(t.a(),r.k("aN<1>")),r=r.c;t.m();){q=t.b
if(q==null)q=r.a(q)
if(q instanceof A.aX)h.$1(q.e)}p=A.bs([$.G(),$.is()],j)
for(j=A.i6(i,i.r,i.$ti.c),t=j.$ti.c;j.m();){r=j.d
if(r==null)r=t.a(r)
for(q=[-1,0,1],o=r.a,r=r.b,n=0;n<3;++n){m=A.r(A.n(q[n]),A.n(1))
l=m.b
k=A.r(o.l(0,l).H(0,m.a.l(0,r)),r.l(0,l))
m=k.a
if(!m.a){l=A.r(A.n(1000),A.n(1))
l=m.l(0,l.b).n(0,l.a.l(0,k.b))<0
m=l}else m=!1
if(m)p.j(0,k)}}p.j(0,p.bX(0,new A.fR()).H(0,A.r(A.n(10),A.n(1))))
j=A.E(p,p.$ti.c)
B.a.W(j)
return A.d1(j,0,A.e9(16,"count",u.S),A.J(j).c).bn(0)},
du(a,b,c,d){var t,s,r,q,p,o,n=a.l(0,A.r(A.n(60),A.n(1))),m=n.b,l=n.a.H(0,m).a2(0,$.a9()).al(0,m),k=A.e([],u.d)
for(m=d!=null,t=u.N,s=u.X,r=0;l.n(0,$.Z())>0;){q=l.n(0,A.n(180))>0?A.n(180):l
p=B.b.U(r,c)
o=A.ag(b.gE()+p)
p=A.o(t,s);++r
p.i(0,"id","m"+B.c.ac(B.b.p(r),4,"0"))
p.i(0,"studentId","s1")
p.i(0,"type","regular")
p.i(0,"minutes",A.r(q,null))
p.i(0,"date",o.p(0))
p.i(0,"utc",o.p(0)+"T02:00:00Z")
if(m)p.i(0,"gradeKey",d)
B.a.j(k,p)
l=l.a2(0,q)}return k},
dI(){var t,s,r,q,p,o,n,m,l,k,j,i,h,g,f,e,d,c,b,a,a0,a1,a2,a3,a4,a5,a6,a7,a8,a9=this,b0="period_monotonic_hours"
if(a9.gar().ax==null)return
t=a9.c.h(0,b0)
t.e=!0
s=a9.aH("2026-11-15")
r=A.ap(A.w(s.h(0,"start")))
r.toString
q=A.ap(A.w(s.h(0,"end"))).gE()-r.gE()
p=a9.e1()
for(o=a9.gaD(),o=A.d1(o,0,A.e9(2,"count",u.S),A.J(o).c),n=o.$ti,o=new A.au(o,o.gD(0),n.k("au<a0.E>")),m=u.f,l=u.N,k=u.X,j=u.K,i=t.b,h=t.a,n=n.k("a0.E");o.m();){g=o.d
if(g==null)g=n.a(g)
for(f=p.length,e=g==null,d=null,c=null,b=0;b<p.length;p.length===f||(0,A.i)(p),++b){a=p[b]
a0=A.j(["period",A.j(["key",s.h(0,"key")],l,k),"timezone",a9.gaS(),"lessons",a9.du(a,r,q,g)],l,j)
a1=a9.a3(b0,"\u671f\u95f4 "+A.l(s.h(0,"key"))+" \u6b63\u5f0f\u8bfe "+a.B()+" \u5c0f\u65f6",new A.fC(a9,a0),m)
if(a1==null)continue
a2=A.aW(A.w(m.a(a1.h(0,"summary")).h(0,"total")))
a2.toString
if(d!=null&&a2.a.l(0,d.b).n(0,d.a.l(0,a2.b))<0){a3=e?"":"\u5e74\u7ea7 "+g+"\u3001"
a4=c.B()
a5=d.B()
a6=a.B()
a7=a2.B()
if(i.length<5){a8=B.f.h(0,h)
a1=A.b7(B.h,!1,l)
a1.$flags=3
B.a.j(i,new A.I("E_SEMANTIC","\u5e73\u53f0\u8bed\u4e49\u6d4b\u8bd5\u300c"+A.l(a8)+"\u300d\u672a\u901a\u8fc7\uff1a"+(a3+"\u671f\u95f4\u6b63\u5f0f\u8bfe "+a4+" \u5c0f\u65f6\u5408\u8ba1 "+a5+" \u5143\uff0c\u589e\u52a0\u5230 "+a6+" \u5c0f\u65f6\u540e\u5408\u8ba1\u53cd\u800c\u4e3a "+a7+" \u5143\uff08\u6bcf\u8282\u8bfe\u6700\u591a 3 \u5c0f\u65f6\u3001\u5168\u90e8\u4e3a\u540c\u4e00\u5b66\u751f\u3001\u65e0\u81ea\u5b9a\u4e49\u65f6\u85aa\uff09"),"",a1))}}c=a
d=a2}}},
dQ(){var t,s,r,q,p,o,n,m,l,k,j,i,h,g,f,e,d,c,b,a,a0,a1,a2,a3,a4,a5,a6,a7,a8,a9,b0,b1=this,b2="replace_no_double_pay",b3="trial",b4=b1.gar(),b5=b4.ax
if(b5==null||b5.c.length===0)return
t=b1.c.h(0,b2)
t.e=!0
s=u.N
r=A.a_(s)
for(q=b5.b,p=q.length,o=0;o<q.length;q.length===p||(0,A.i)(q),++o){n=q[o]
m=n.a
if((m==null?"add":m)==="replace")r.j(0,n.b)}l=b1.aH("2026-11-15")
q=A.ap(A.w(l.h(0,"start")))
q.toString
k=new A.fJ(q,B.a.gap(b1.gaD()))
q=A.e([k.$2("r1",0),k.$2("r2",1),k.$3$student("custom",2,"s2"),k.$3$noShow("noshow",3,!0)],u.d)
if(b4.as.C(b3))q.push(k.$3$type(b3,4,b3))
j=new A.fI(b1,l,A.j(["s2",A.j(["customHourlyRate",A.r(A.n(100),A.n(1))],s,u.G)],s,u.q))
i=new A.fK(b1,r)
b4=u.f
h=b1.a3(b2,"\u66ff\u4ee3\u6309\u8bfe\u8ba1\u85aa\u7684\u6df7\u5408\u8bfe\u6b21",new A.fG(b1,j,q),b4)
if(h==null)return
g=i.$1(h)
p=u.b
f=p.a(h.h(0,"sessions"))
e=p.a(f==null?null:f.h(0,"byLesson"))
if(e==null)e=B.e
m=u.X
d=A.o(m,u.gQ)
for(c=u.W,b=c.a(b4.a(h.h(0,"period")).h(0,"replaced")),a=b.length,o=0;o<b.length;b.length===a||(0,A.i)(b),++o){a0=b4.a(b[o])
a1=a0.h(0,"lessonId")
a2=A.a_(m)
for(a0=c.a(a0.h(0,"lineIds")),a3=a0.length,a4=0;a4<a0.length;a0.length===a3||(0,A.i)(a0),++a4)a2.j(0,a0[a4])
d.i(0,a1,a2)}for(m=q.length,c=t.b,b=t.a,o=0;o<q.length;q.length===m||(0,A.i)(q),++o){a5=A.w(q[o].h(0,"id"))
a6=p.a(e.h(0,a5))
if(a6==null)a6=B.e
a7=$.G()
for(a=a6.gL(),a=a.gv(a);a.m();){a0=a.gq()
a1=d.h(0,a5)
a1=a1==null?null:a1.t(0,a0.a)
if(a1!==!0){a0=A.aW(A.w(a0.b))
a1=a0.b
a2=a7.b
a7=A.r(a7.a.l(0,a1).H(0,a0.a.l(0,a2)),a2.l(0,a1))}}a=$.G()
if(a7.a.l(0,a.b).n(0,a.a.l(0,a7.b))>0){a8=b1.a3(b2,"\u53bb\u6389\u8bfe\u6b21 "+a5,new A.fH(b1,j,q,a5),b4)
if(a8==null)continue
a9=i.$1(a8)
if(!a9.N(0,g)){a=a7.B()
a0=r.A(0,"\u3001")
a1=g.B()
a2=a9.B()
if(c.length<5){a3=B.f.h(0,b)
b0=A.b7(B.h,!1,s)
b0.$flags=3
B.a.j(c,new A.I("E_SEMANTIC","\u5e73\u53f0\u8bed\u4e49\u6d4b\u8bd5\u300c"+A.l(a3)+"\u300d\u672a\u901a\u8fc7\uff1a"+("\u8bfe\u6b21\u300c"+a5+"\u300d\u4ecd\u6309\u8bfe\u8ba1\u85aa "+a+" \u5143\uff0c\u540c\u65f6\u4e5f\u8ba1\u5165\u4e86 mode \u4e3a replace \u7684\u671f\u95f4\u660e\u7ec6\uff08"+a0+"\uff09\uff1a\u53bb\u6389\u8fd9\u8282\u8bfe\u540e\u8fd9\u4e9b\u660e\u7ec6\u5408\u8ba1\u7531 "+a1+" \u5143\u53d8\u4e3a "+a2+" \u5143\u3002\u66ff\u4ee3\u58f0\u660e\u7684 when \u5e94\u8986\u76d6\u8fd9\u4e9b\u660e\u7ec6\u7edf\u8ba1\u7684\u5168\u90e8\u8bfe\u6b21\uff1b\u5982\u679c\u8fd9\u6761\u660e\u7ec6\u672c\u6765\u5c31\u662f\u5728\u6309\u8bfe\u8ba1\u85aa\u4e4b\u5916\u53e6\u52a0\u7684\u94b1\uff0c\u8bf7\u628a\u5b83\u7684 mode \u6539\u4e3a add"),"",b0))}}}}},
dv(){var t,s,r,q,p,o,n,m,l,k,j,i,h,g,f,e,d,c,b,a,a0,a1,a2,a3,a4,a5,a6,a7,a8,a9,b0,b1,b2=this,b3="obligation_conservation",b4="deterministic",b5="id",b6="redemptions",b7="E_SEMANTIC",b8="byId"
if(b2.gar().at.length===0)return
t=b2.c
s=t.h(0,b3)
s.e=!0
t.h(0,b4).e=!0
r=B.a.gap(b2.gaD())
q=new A.fB(r)
p=u.N
o=A.o(p,u.X)
o.i(0,b5,"conv")
o.i(0,"type","trial_converted")
o.i(0,"utc","2026-11-01T02:00:00Z")
o.i(0,"date","2026-11-01")
o.i(0,"studentId","s1")
o.i(0,"institutionId","semantic-institution")
if(r!=null)o.i(0,"grade",A.j(["key",r],p,p))
n=u.K
o.i(0,"trial",A.j(["kind","new_sign","converted",!0],p,n))
o.i(0,"lesson",A.j(["id","t1","type","trial","minutes",A.r(A.n(40),A.n(1))],p,n))
o=A.e([o],u.d)
for(m=2;m<=8;++m)o.push(q.$1(m))
n=u.f
l=b2.a3(b3,"\u8bd5\u542c\u8f6c\u5316\u540e\u8fde\u7eed 7 \u8282\u6b63\u5f0f\u8bfe",new A.fy(b2,o),n)
if(l==null)return
for(k=u.W,j=k.a(l.h(0,"obligations")),i=j.length,h=u.G,g=s.b,f=s.a,e=0;e<j.length;j.length===i||(0,A.i)(j),++e){d=n.a(j[e])
c=h.a(d.h(0,"total"))
b=$.G()
for(a=k.a(l.h(0,b6)),a0=a.length,a1=0;a1<a.length;a.length===a0||(0,A.i)(a),++a1){a2=n.a(a[a1])
if(J.H(a2.h(0,"obligationId"),d.h(0,b5))){a3=h.a(a2.h(0,"units"))
a4=a3.a
if(a4.a){a5=A.l(d.h(0,b5))
a6=a3.p(0)
if(g.length<5){a7=B.f.h(0,f)
a8=A.b7(B.h,!1,p)
a8.$flags=3
B.a.j(g,new A.I(b7,"\u5e73\u53f0\u8bed\u4e49\u6d4b\u8bd5\u300c"+A.l(a7)+"\u300d\u672a\u901a\u8fc7\uff1a"+("\u6743\u76ca\u300c"+a5+"\u300d\u51fa\u73b0\u8d1f\u7684\u5151\u73b0\u6570\u91cf "+a6),"",a8))}}a5=a3.b
a6=b.b
b=A.r(b.a.l(0,a5).H(0,a4.l(0,a6)),a6.l(0,a5))}}a9=h.a(d.h(0,"remaining"))
a=a9.a
if(!a.a){a0=a9.b
a4=b.b
a0=!A.r(b.a.l(0,a0).H(0,a.l(0,a4)),a4.l(0,a0)).N(0,c)
a=a0}else a=!0
if(a){a=A.l(d.h(0,b5))
a0=c.B()
a4=b.B()
a5=a9.B()
if(g.length<5){a6=B.f.h(0,f)
a8=A.b7(B.h,!1,p)
a8.$flags=3
B.a.j(g,new A.I(b7,"\u5e73\u53f0\u8bed\u4e49\u6d4b\u8bd5\u300c"+A.l(a6)+"\u300d\u672a\u901a\u8fc7\uff1a"+("\u6743\u76ca\u300c"+a+"\u300d\u603b\u91cf "+a0+"\uff0c\u5df2\u5151\u73b0 "+a4+"\uff0c\u5269\u4f59 "+a5+"\uff0c\u4e0d\u5b88\u6052"),"",a8))}}}b0=b2.a3(b4,"\u6743\u76ca\u5206\u6279\u5904\u7406\uff08\u524d 4 \u4e2a\u4e8b\u4ef6\uff09",new A.fz(b2,o),n)
if(b0==null)return
b1=b2.a3(b4,"\u6743\u76ca\u5206\u6279\u5904\u7406\uff08\u5176\u4f59\u4e8b\u4ef6\uff09",new A.fA(b2,o,b0),n)
if(b1==null)return
p=k.a(b0.h(0,b6)).length
o=k.a(b1.h(0,b6)).length
if(A.N(b1.h(0,b8))!==A.N(l.h(0,b8))||p+o!==k.a(l.h(0,b6)).length){t=t.h(0,b4)
t.toString
t.b8("\u540c\u4e00\u6279\u4e8b\u4ef6\u4e00\u6b21\u5904\u7406\u4e0e\u5206\u4e24\u6b21\u5904\u7406\uff08\u5e26\u4e0a\u7b2c\u4e00\u6b21\u8f93\u51fa\u7684\u6743\u76ca\u5feb\u7167\uff09\u7ed3\u679c\u4e0d\u540c\uff1a\u4e00\u6b21\u5904\u7406 "+A.N(l.h(0,b8))+"\uff0c\u5206\u4e24\u6b21 "+A.N(b1.h(0,b8)))}}}
A.fL.prototype={
$1(a){return u.n.a(a).a},
$S:10}
A.fM.prototype={
$1(a){return u.n.a(a).a},
$S:10}
A.fN.prototype={
$0(){return this.a.a.aE(this.b)},
$S:0}
A.fO.prototype={
$0(){return this.a.a.aE(this.b)},
$S:0}
A.fP.prototype={
$0(){return this.a.a.aE(this.b)},
$S:0}
A.fx.prototype={
$1(a){return A.j(["lessons",u.x.a(a),"students",this.a],u.N,u.X)},
$S:11}
A.fu.prototype={
$0(){return this.a.a.av(this.b.$1(this.c))},
$S:0}
A.fv.prototype={
$0(){var t=this.c,s=A.J(t).k("bP<1>")
t=A.E(new A.bP(t,s),s.k("a0.E"))
return this.a.a.av(this.b.$1(t))},
$S:0}
A.fw.prototype={
$0(){return this.a.a.av(this.b.$1(this.c))},
$S:0}
A.fD.prototype={
$0(){var t,s,r,q,p,o,n=this,m="start",l="end",k=n.b,j=n.c,i=k.aH(j),h=A.ap(A.w(i.h(0,m)))
h.toString
t=A.ap(A.w(i.h(0,l)))
t.toString
s="["+A.l(i.h(0,m))+", "+A.l(i.h(0,l))+")"
r=n.a
if(B.b.n(r.a.gE(),h.gE())<0||B.b.n(r.a.gE(),t.gE())>=0)return"\u65e5\u671f "+j+" \u4e0d\u5728\u5b83\u6240\u5c5e\u7684\u671f\u95f4 "+s+" \u5185"
q=n.d
if(q.a==="rolling_days"){if(t.N(0,A.ag(r.a.gE()+1))){k=r.a
t=q.f
t.toString
t=!h.N(0,A.ag(k.gE()+(1-t)))
k=t}else k=!0
return k?"\u6eda\u52a8\u671f\u95f4 "+j+" \u7684\u7a97\u53e3\u5e94\u4e3a\u622a\u81f3\u5f53\u5929\u7684\u6700\u8fd1 "+A.l(q.f)+" \u5929\uff0c\u5b9e\u9645 "+s:null}p=k.aH(t.p(0))
o=k.aH(A.ag(h.gE()+-1).p(0))
return!J.H(p.h(0,m),i.h(0,l))||!J.H(o.h(0,l),i.h(0,m))?"\u671f\u95f4 "+s+" \u4e0e\u76f8\u90bb\u671f\u95f4 ["+A.l(o.h(0,m))+", "+A.l(o.h(0,l))+")\u3001["+A.l(p.h(0,m))+", "+A.l(p.h(0,l))+") \u6ca1\u6709\u9996\u5c3e\u76f8\u63a5":null},
$S:55}
A.fE.prototype={
$0(){return A.ea(this.a.a,this.b)},
$S:0}
A.fQ.prototype={
$1(a){var t,s,r,q,p,o
for(t=a.a,s=t.length,r=this.a,q=0;q<t.length;t.length===s||(0,A.i)(t),++q){p=t[q]
r.j(0,p.b)
o=p.c
if(o!=null)r.j(0,o)}},
$S:56}
A.fR.prototype={
$2(a,b){var t=u.G
t.a(a)
t.a(b)
return a.n(0,b)>0?a:b},
$S:57}
A.fC.prototype={
$0(){return A.ea(this.a.a,this.b)},
$S:0}
A.fJ.prototype={
$5$noShow$student$type(a,b,c,d,e){var t,s=u.N,r=A.o(s,u.X)
r.i(0,"id",a)
r.i(0,"studentId",d)
r.i(0,"type",e)
r.i(0,"noShow",c)
r.i(0,"minutes",A.r(A.n(90),A.n(1)))
t=this.a
r.i(0,"date",A.ag(t.gE()+b).p(0))
r.i(0,"utc",A.ag(t.gE()+b).p(0)+"T02:00:00Z")
t=this.b
if(t!=null)r.i(0,"gradeKey",t)
if(e==="trial")r.i(0,"trial",A.j(["kind","new_sign","converted",!1],s,u.K))
return r},
$2(a,b){return this.$5$noShow$student$type(a,b,!1,"s1","regular")},
$3$student(a,b,c){return this.$5$noShow$student$type(a,b,!1,c,"regular")},
$3$noShow(a,b,c){return this.$5$noShow$student$type(a,b,c,"s1","regular")},
$3$type(a,b,c){return this.$5$noShow$student$type(a,b,!1,"s1",c)},
$S:58}
A.fI.prototype={
$1(a){var t,s
u.x.a(a)
t=u.N
s=u.X
return A.j(["period",A.j(["key",this.b.h(0,"key")],t,s),"timezone",this.a.gaS(),"lessons",a,"students",this.c],t,s)},
$S:11}
A.fK.prototype={
$1(a){var t,s,r,q,p,o,n,m,l,k=u.f
k.a(a)
t=$.G()
for(s=u.W.a(k.a(a.h(0,"period")).h(0,"lines")),r=s.length,q=this.b,p=0;p<s.length;s.length===r||(0,A.i)(s),++p){o=k.a(s[p])
if(q.t(0,o.h(0,"lineId"))){n=A.aW(A.w(o.h(0,"amount")))
m=n.b
l=t.b
t=A.r(t.a.l(0,m).H(0,n.a.l(0,l)),l.l(0,m))}}return t},
$S:59}
A.fG.prototype={
$0(){return A.ea(this.a.a,this.b.$1(this.c))},
$S:0}
A.fH.prototype={
$0(){var t=this,s=t.c,r=A.J(s)
s=A.E(new A.V(s,r.k("z(1)").a(new A.fF(t.d)),r.k("V<1>")),u.f)
return A.ea(t.a.a,t.b.$1(s))},
$S:0}
A.fF.prototype={
$1(a){return!J.H(u.f.a(a).h(0,"id"),this.a)},
$S:12}
A.fB.prototype={
$1(a){var t,s="2026-11-"+B.c.ac(B.b.p(a),2,"0"),r=u.N,q=A.o(r,u.X),p="l"+a
q.i(0,"id",p)
q.i(0,"type","lesson_completed")
q.i(0,"utc",s+"T02:00:00Z")
q.i(0,"date",s)
q.i(0,"studentId","s1")
q.i(0,"institutionId","semantic-institution")
t=this.a
if(t!=null)q.i(0,"grade",A.j(["key",t],r,r))
q.i(0,"lesson",A.j(["id",p,"type","regular","minutes",A.r(A.n(120),A.n(1))],r,u.K))
return q},
$S:61}
A.fy.prototype={
$0(){return this.a.a.aL(A.j(["events",this.b],u.N,u.x))},
$S:0}
A.fz.prototype={
$0(){var t=this.b
return this.a.a.aL(A.j(["events",A.d1(t,0,A.e9(4,"count",u.S),A.J(t).c).bn(0)],u.N,u.x))},
$S:0}
A.fA.prototype={
$0(){var t=this.b
return this.a.a.aL(A.j(["events",A.d1(t,4,null,A.J(t).c).bn(0),"obligations",this.c.h(0,"obligations")],u.N,u.X))},
$S:0}
A.aC.prototype={}
A.h0.prototype={
$1(a){var t
u.f.a(a)
t=this.a.a
return J.H(a.h(0,"lineId"),t)||J.H(a.h(0,"line"),t)},
$S:12}
A.e7.prototype={
aM(){var t,s,r,q,p=this,o=p.a,n=o.x
if(n==null)n="user"
t=p.b
s=n==="official"?"\u5b98\u65b9":"\u975e\u5b98\u65b9"
r=o.y==="group"?"\uff0c\u8ba1\u85aa\u7ec4\u7ea7\u89c4\u5219\uff08\u8bfb\u53d6\u8ba1\u85aa\u7ec4\u5185\u5168\u90e8\u673a\u6784\u7684\u8bfe\u6b21\uff09":"\uff0c\u673a\u6784\u7ea7\u89c4\u5219"
B.a.j(t,"\u89c4\u5219\u5305\u300c"+o.r+"\u300d\uff1aID "+o.f+"\uff0c\u7248\u672c "+o.w+"\uff0c\u89c4\u5219\u8bed\u8a00 1\uff0c\u6765\u6e90 "+n+"\uff08"+s+"\uff09"+r+"\u3002")
q=o.d.h(0,"description")
if(typeof q=="string"&&q.length!==0)B.a.j(t,"\u4f5c\u8005\u8bf4\u660e\uff08\u539f\u6587\uff0c\u4e0d\u53c2\u4e0e\u8ba1\u7b97\uff09\uff1a"+q)
B.a.j(t,"\u4ee5\u4e0b\u662f\u6309\u89c4\u5219\u5185\u5bb9\u9010\u6761\u751f\u6210\u7684\u4e2d\u6587\u8bf4\u660e\uff1a")
p.dB()
p.dl()
p.df()
p.dV()
p.dw()
p.dF()
p.e0()
return t},
dB(){var t,s,r,q=this,p=q.b
B.a.j(p,"\u4e00\u3001\u53c2\u6570\uff08\u8001\u5e08\u586b\u5199\uff09")
t=q.a.z
if(t.a===0){B.a.j(p,"  \u65e0\u53c2\u6570\u3002")
return}for(t=new A.P(t,t.r,t.e,A.v(t).k("P<2>")),s=0;t.m();){r=t.d;++s
B.a.j(p,"  "+s+". "+r.a+"\u300c"+r.b+"\u300d\uff1a"+q.dA(r)+"\uff1b"+q.dz(r)+"\u3002")}},
dA(a){var t,s,r
switch(a.c){case"grade_columns":t=a.e.gaq()
s=A.v(t)
return"\u5e74\u7ea7\u8868\uff08\u5e74\u7ea7\u7531\u673a\u6784\u8bbe\u7f6e\uff09\uff0c\u6bcf\u4e2a\u5e74\u7ea7\u586b\u5199\uff1a"+A.hR(t,s.k("c(p.E)").a(new A.fU(this)),s.k("p.E"),u.N).A(0,"\u3001")
case"tiers":r=a.f
if(r==null)t=""
else{t=A.v(r).k("a7<1,2>")
t="\uff0c\u6bcf\u6863\u5b57\u6bb5\uff1a"+A.hR(new A.a7(r,t),t.k("c(p.E)").a(new A.fV(this)),t.k("p.E"),u.N).A(0,"\u3001")}return"\u6863\u4f4d\u8868\uff08\u53ef\u589e\u5220\u6863\uff1b\u6bcf\u6863 from \u542b\u672c\u503c\u3001to \u4e0d\u542b\u672c\u503c\uff09"+t
default:t=a.d
t.toString
return this.b0(t)}},
b0(a){var t=a.a,s=B.x.h(0,t),r=A.e([s==null?t:s],u.s)
if(B.H.t(0,t)){s=a.b
B.a.j(r,"\u6700\u591a "+A.l(s==null?B.O.h(0,t):s)+" \u4f4d\u5c0f\u6570")
t=a.c
if(t!=null)B.a.j(r,"\u4e0d\u5c0f\u4e8e "+t.B())
t=a.d
if(t!=null)B.a.j(r,"\u4e0d\u5927\u4e8e "+t.B())}t=a.e
if(t!=null)B.a.j(r,"\u53ef\u9009\uff1a"+B.a.A(t,"\u3001"))
return B.a.A(r,"\uff0c")},
dz(a){var t,s,r,q
if(!a.r||a.w==null)return"\u6ca1\u6709\u9ed8\u8ba4\u503c\uff0c\u5fc5\u987b\u586b\u5199"
t=a.w
if(t instanceof A.aA){s=t.b
if(s.a===0)return"\u9ed8\u8ba4\u672a\u9884\u586b\u4efb\u4f55\u5e74\u7ea7"
r=A.v(s).k("O<1>")
q=A.E(new A.O(s,r),r.k("p.E"))
B.a.W(q)
s=A.J(q)
return"\u9ed8\u8ba4\uff1a"+new A.R(q,s.k("c(1)").a(new A.fT(this,t)),s.k("R<1,c>")).A(0,"\uff1b")}if(t instanceof A.ae)return"\u9ed8\u8ba4\uff1a"+this.b1(t)
return"\u9ed8\u8ba4 "+this.b2(t)},
c3(a){var t,s
u.f.a(a)
t=a.gM()
s=A.E(t,A.v(t).k("p.E"))
B.a.W(s)
t=A.J(s)
return new A.R(s,t.k("c(1)").a(new A.fS(this,a)),t.k("R<1,c>")).A(0,"\u3001")},
b1(a){var t,s,r,q,p,o,n,m=u.da.a(a).a
if(m.length===0)return"\u6ca1\u6709\u4efb\u4f55\u6863"
t=A.e([],u.s)
for(s=m.length,r=0;r<m.length;m.length===s||(0,A.i)(m),++r){q=m[r]
p=q.b.B()
o=q.c
o=o==null?"":"\u3001to "+o.B()
n=q.d
n=n.a===0?"":"\u3001"+this.c3(n)
t.push("\u7b2c "+(q.a+1)+" \u6863 from "+p+o+n)}return B.a.A(t,"\uff1b")},
dl(){var t,s,r=this.a.Q
if(r.a===0)return
t=this.b
B.a.j(t,"\u4e8c\u3001\u81ea\u5b9a\u4e49\u5b57\u6bb5")
for(r=new A.P(r,r.r,r.e,A.v(r).k("P<2>"));r.m();){s=r.d
B.a.j(t,"  "+s.b+"\u300c"+s.d+"\u300d\uff1a\u8bb0\u5f55\u5728"+A.l(B.P.h(0,s.c))+"\u4e0a\uff0c"+this.b0(s.e)+"\uff0c\u7a33\u5b9a\u5b57\u6bb5 ID "+s.a+"\u3002")}},
df(){var t,s,r,q,p,o,n=this.a.b
if(n.a===0)return
t=this.b
B.a.j(t,"\u4e09\u3001\u516c\u5171\u5b9a\u4e49\uff08\u53ef\u88ab\u591a\u5904\u5f15\u7528\uff0c\u8bb0\u4f5c\u3014\u5b9a\u4e49 \u540d\u79f0\u3015\uff09")
s=A.v(n).k("O<1>")
r=A.E(new A.O(n,s),s.k("p.E"))
B.a.W(r)
for(s=r.length,q=0;q<r.length;r.length===s||(0,A.i)(r),++q){p=r[q]
o=n.h(0,p)
o.toString
B.a.j(t,"  \u3014\u5b9a\u4e49 "+p+"\u3015 = "+new A.at(this,"\u8be5\u9879").T(o)+"\u3002")}},
dV(){var t,s,r,q,p,o,n=this.b
B.a.j(n,"\u56db\u3001\u5355\u8282\u8bfe")
t=this.a.as
if(t.ga0(t)){B.a.j(n,"  \u6ca1\u6709\u5355\u8282\u8bfe\u9636\u6bb5\uff1a\u6bcf\u8282\u8bfe\u90fd\u4e0d\u6309\u8bfe\u8ba1\u85aa\u3002")
return}for(s=B.i.gM(),s=s.gv(s);s.m();){r=s.gq()
q=t.h(0,r)
if(q==null){B.a.j(n,r==="noShow"?"  \u672a\u58f0\u660e\u9e3d\u5b50\u8bfe\u5206\u652f\uff1a\u4efb\u4f55\u8bfe\u578b\u7684\u9e3d\u5b50\u8bfe\u90fd\u6ca1\u6709\u85aa\u8d44\u3002":"  \u672a\u58f0\u660e"+A.l(B.i.h(0,r))+"\uff1a"+A.l(B.U.h(0,r))+"\u65e0\u6cd5\u8ba1\u4ef7\uff08\u62a5\u9519\uff09\u3002")
continue}B.a.j(n,"  "+A.l(B.i.h(0,r))+"\uff08"+A.l(B.U.h(0,r))+"\uff09\u8f93\u51fa\uff1a")
for(r=q.b,p=r.length,o=0;o<r.length;r.length===p||(0,A.i)(r),++o)B.a.j(n,"    \xb7 "+this.ci(r[o]))}},
ci(a){var t,s=this,r="\u8be5\u9879",q=A.e(["\u660e\u7ec6\u300c"+a.c+"\u300d\uff08lineId "+a.b+"\uff0c"+A.l(B.aO.h(0,a.d))+"\uff09\u91d1\u989d = "+new A.at(s,r).T(a.e.a)+"\uff0c\u6700\u7ec8\u6309\u56db\u820d\u4e94\u5165\uff08\u8fdc\u79bb\u96f6\uff09\u53d6\u6574\u5230\u5206"],u.s),p=a.r
if(p!=null)B.a.j(q,"\u4ec5\u5f53 "+new A.at(s,r).T(p.a)+" \u65f6\u8f93\u51fa\u8fd9\u6761\u660e\u7ec6")
p=a.w
if(p!=null)B.a.j(q,"\u539f\u56e0\uff1a"+p)
p=a.x
if(p!=null)B.a.j(q,"\u539f\u56e0 = "+new A.at(s,r).T(p.a))
p=a.y
if(p!=null)B.a.j(q,"\u9644\u5e26\u660e\u7ec6\u6570\u636e = "+new A.at(s,r).T(p.a))
p=a.z
if(p!=null){t=a.a
B.a.j(q,(t==null?"add":t)==="replace"?"\u65b9\u5f0f\uff1a\u66ff\u4ee3\u6309\u8bfe\u8ba1\u85aa\uff08\u88ab\u66ff\u4ee3\u7684\u5355\u8282\u660e\u7ec6\u4e0d\u518d\u53d1\u653e\uff0c\u6539\u53d1\u8fd9\u6761\u91d1\u989d\uff09":"\u65b9\u5f0f\uff1a\u5728\u6309\u8bfe\u8ba1\u85aa\u4e4b\u5916\u53e6\u52a0")
B.a.j(q,"\u7ed3\u7b97\u65b9\u5f0f\uff1a"+A.l(B.aQ.h(0,p)))}return B.a.A(q,"\uff1b")+"\u3002"},
dw(){var t,s,r,q,p,o,n,m,l,k,j,i,h,g,f,e=this,d="\u8be5\u9879",c=e.a.at
if(c.length===0)return
t=e.b
B.a.j(t,"\u4e94\u3001\u5ef6\u8fdf\u6743\u76ca")
for(s=c.length,r=u.s,q=0;q<c.length;c.length===s||(0,A.i)(c),++q){p=c[q]
o=p.ch==="/conversionReward"?"\uff08\u7531 conversionReward \u7b80\u5199\u751f\u6210\uff09":""
n=p.b==="trial_converted"?"\u8bd5\u542c\u8f6c\u5316":"\u5b8c\u6210\u8bfe\u6b21"
m=p.e==="hours"?"\u5c0f\u65f6":"\u5143"
l=p.c
l=l==null?"":"\u4e14 "+new A.at(e,d).T(l.a)
k=new A.at(e,d).T(p.d.a)
if(p.f)j="\u521b\u5efa\u540e\u7acb\u5373\u4e00\u6b21\u5151\u73b0"
else{j=p.w
j=j==null?"":"\uff08\u6761\u4ef6\uff1a"+new A.at(e,d).T(j.a)+"\uff09"
j="\u81ea\u521b\u5efa\u540e\u7b2c "+p.x+" \u6b21\u6ee1\u8db3\u6761\u4ef6\u7684\u300c\u5b8c\u6210\u8bfe\u6b21\u300d\u4e8b\u4ef6\u8d77\u5151\u73b0"+j+"\uff0c\u5171\u5206 "+p.y+" \u671f\u3001\u6bcf\u6b21\u7b26\u5408\u6761\u4ef6\u7684\u4e8b\u4ef6\u5151\u73b0\u4e00\u671f\uff0c\u6bcf\u6b21\u4e8b\u4ef6\u6700\u591a\u5151\u73b0 "+p.z+" \u9879"}i=B.i.h(0,p.Q)
h=p.as==="origin"?"\u4f7f\u7528\u521b\u5efa\u65f6\u7684\u89c4\u5219\u4fee\u8ba2\u4e0e\u5b66\u751f\u8d44\u6599\uff08origin\uff09":"\u4f7f\u7528\u5151\u73b0\u65f6\u7684\u89c4\u5219\u4fee\u8ba2\u4e0e\u5b66\u751f\u8d44\u6599\uff08current\uff09"
g=p.CW==="per_lesson"?"\u5151\u73b0\u91d1\u989d\u50cf\u5355\u8282\u8bfe\u4e00\u6837\u7531\u8001\u5e08\u5355\u72ec\u7ed3\u7b97\uff08per_lesson\uff09":"\u5151\u73b0\u91d1\u989d\u4e0d\u5355\u72ec\u7ed3\u7b97\uff0c\u968f\u6240\u5728\u671f\u95f4\u9501\u5b9a\u6216\u7ed3\u7b97\uff08with_period\uff09"
f=p.at
f=f==null?"\u6c38\u4e0d\u8fc7\u671f":"\u81ea\u521b\u5efa\u65e5\u8d77\u7b2c "+A.l(f)+" \u5929\u8d77\u8fc7\u671f\uff0c\u5269\u4f59\u4f5c\u5e9f"
f=A.e(["\u6743\u76ca\u300c"+p.a+"\u300d"+o+"\uff1a\u53d1\u751f\u300c"+n+"\u300d\u4e8b\u4ef6"+l+"\u65f6\u521b\u5efa\uff0c\u6743\u76ca\u503c = "+k+"\uff08\u5355\u4f4d\uff1a"+m+"\uff1b\u4e3a 0 \u65f6\u4e0d\u521b\u5efa\uff09",j,"\u5151\u73b0\u65f6\u6309"+A.l(i)+"\u8ba1\u4ef7\uff0c"+h,g,f],r)
l=p.ax
if(l!=null)f.push("\u6ee1\u8db3 "+new A.at(e,d).T(l.a)+" \u65f6\u53d6\u6d88")
l=p.ay
k=l.h(0,"onSourceDeleted")
k.toString
k=B.t.h(0,k)
k.toString
j=l.h(0,"onStudentMoved")
j.toString
j=B.t.h(0,j)
j.toString
i=l.h(0,"onRuleUpgrade")
i.toString
i=B.t.h(0,i)
i.toString
h=l.h(0,"onExpired")
h.toString
h=B.t.h(0,h)
h.toString
l=l.h(0,"onSettled")
l.toString
l=B.t.h(0,l)
l.toString
f.push("\u6765\u6e90\u5220\u9664\u65f6"+k+"\uff0c\u5b66\u751f\u6362\u673a\u6784\u65f6"+j+"\uff0c\u89c4\u5219\u5347\u7ea7\u65f6"+i+"\uff0c\u5230\u671f\u540e"+h+"\uff0c\u5df2\u7ed3\u7b97\u7684\u5151\u73b0\u5728\u6765\u6e90\u5220\u9664\u65f6"+l)
B.a.j(t,"  "+(B.a.A(f,"\uff1b")+"\u3002"))}},
dF(){var t,s,r,q,p=this,o=p.a,n=o.ay,m=o.ax
o=n==null
if(o&&m==null)return
t=p.b
B.a.j(t,"\u516d\u3001\u671f\u95f4\u6c47\u603b")
if(!o)B.a.j(t,"  \u671f\u95f4\uff1a"+p.dG(n)+"\u3002")
if(m==null){B.a.j(t,"  \u53ea\u58f0\u660e\u4e86\u671f\u95f4\u5b9a\u4e49\uff0c\u6ca1\u6709\u671f\u95f4\u660e\u7ec6\u3002")
return}for(o=m.c,s=o.length,r=0;r<o.length;o.length===s||(0,A.i)(o),++r){q=o[r]
B.a.j(t,"  \u66ff\u4ee3\u6309\u8bfe\u8ba1\u85aa\uff1a\u6ee1\u8db3 "+new A.at(p,"\u8be5\u8bfe\u6b21").T(q.a.a)+" \u7684\u8bfe\u6b21\uff0c\u5176\u5355\u8282\u660e\u7ec6 "+B.a.A(q.b,"\u3001")+" \u4e0d\u518d\u6309\u8bfe\u53d1\u653e\uff0c\u6539\u7531\u672c\u671f\u95f4\u91d1\u989d\u66ff\u4ee3\u3002")}for(o=m.b,s=o.length,r=0;r<o.length;o.length===s||(0,A.i)(o),++r)B.a.j(t,"  \xb7 "+p.ci(o[r]))},
dG(a){var t,s,r=a.a
A:{if("calendar_week"===r){t=a.d
t.toString;--t
if(!(t>=0&&t<7))return A.b(B.M,t)
t="\u81ea\u7136\u5468\uff08"+("\u661f\u671f"+B.M[t])+"\u8d77\uff09"
break A}if("calendar_month"===r){t="\u81ea\u7136\u6708"
break A}if("calendar_quarter"===r){t="\u81ea\u7136\u5b63\u5ea6"
break A}if("fixed_cycle"===r){t="\u6bcf\u6708 "+A.l(a.e)+" \u65e5\u5f00\u8d26\u7684\u56fa\u5b9a\u5468\u671f\uff08\u5f53\u6708\u6ca1\u6709\u8be5\u65e5\u65f6\u53d6\u6708\u672b\uff09"
break A}t="\u622a\u81f3\u67d0\u65e5\u7684\u6700\u8fd1 "+A.l(a.f)+" \u5929\uff08\u6eda\u52a8\uff09"
break A}s=a.b
t=A.e([t,"\u672c\u5730\u65e5\u671f\u534a\u5f00\u533a\u95f4 [\u5f00\u59cb, \u7ed3\u675f)",s==="account_frozen"?"\u6309\u8bfe\u6b21\u8bb0\u8bfe\u65f6\u51bb\u7ed3\u7684\u672c\u5730\u65e5\u671f\u5f52\u671f\uff08account_frozen\uff09":"\u65f6\u533a "+s],u.s)
s=a.c
if(s!=null)t.push("\u671f\u95f4\u7ed3\u675f\u540e\u5bbd\u9650 "+A.l(s)+" \u5929")
return B.a.A(t,"\uff0c")},
e0(){var t,s,r,q,p,o,n,m,l,k,j="expectError",i=this.b
B.a.j(i,"\u4e03\u3001\u6d4b\u8bd5\u6837\u4f8b")
t=this.a
s=t.c
if(s==null)r="  \u672a\u63d0\u4f9b\u5e73\u53f0\u8bed\u4e49\u6d4b\u8bd5\u53c2\u6570\uff08semanticParams\uff1b\u5b98\u65b9\u5305\u4e0e\u6295\u7a3f\u5305\u5fc5\u586b\uff09\u3002"
else{r=s.gM()
r=A.E(r,A.v(r).k("p.E"))
B.a.W(r)
r="  \u5e73\u53f0\u8bed\u4e49\u6d4b\u8bd5\u53c2\u6570\uff08semanticParams\uff0c\u53ea\u7528\u4e8e\u5e73\u53f0\u68c0\u67e5\uff0c\u4e0d\u53c2\u4e0e\u8ba1\u85aa\uff09\uff1a"+B.a.A(r,"\u3001")+"\u3002"}B.a.j(i,r)
t=t.ch
if(J.ed(t)){B.a.j(i,"  \u6ca1\u6709\u6d4b\u8bd5\u6837\u4f8b\u3002")
return}for(r=u.f,q=0;q<t.length;){p=t[q]
o=r.b(p)
n=o&&typeof p.h(0,"name")=="string"?A.w(p.h(0,"name")):"\u7b2c "+(q+1)+" \u6761"
m=A.jX(p)
l=o&&p.h(0,j)!=null;++q
o=B.b2.h(0,m)
if(o==null)o="\u672a\u77e5\u9636\u6bb5"
k=l?"\uff0c\u9884\u671f\u62a5\u9519 "+A.l(p.h(0,j)):""
B.a.j(i,"  "+q+". \u300c"+n+"\u300d\uff08"+o+k+"\uff09")}},
b2(a){if(a==null)return"\u7a7a"
if(a instanceof A.k)return a.B()
if(A.a5(a))return a?"\u662f":"\u5426"
if(typeof a=="string")return"\u300c"+a+"\u300d"
if(a instanceof A.ae)return"\u3014"+this.b1(a)+"\u3015"
return A.l(a)}}
A.fU.prototype={
$1(a){u.A.a(a)
return a.a+"\u300c"+a.b+"\u300d\uff08"+this.a.b0(a.c)+"\uff09"},
$S:62}
A.fV.prototype={
$1(a){u.bj.a(a)
return a.a+"\uff08"+this.a.b0(a.b)+"\uff09"},
$S:63}
A.fT.prototype={
$1(a){var t
A.w(a)
t=this.b.b.h(0,a)
t.toString
return a+"\uff08"+this.a.c3(t)+"\uff09"},
$S:1}
A.fS.prototype={
$1(a){A.w(a)
return a+" "+this.a.b2(this.b.h(0,a))},
$S:1}
A.at.prototype={
T(a3){var t,s,r,q,p,o,n,m,l,k,j,i,h,g,f,e,d,c,b,a,a0,a1=this,a2=null
u.U.a(a3)
if(a3 instanceof A.b8)return a1.a.b2(a3.e)
if(a3 instanceof A.ar)return a1.cA(a3)
if(a3 instanceof A.aB)return a1.bH(a3.e)
if(a3 instanceof A.ba)return"\u3014\u5b9a\u4e49 "+a3.e+"\u3015"
if(a3 instanceof A.bC)return a1.d3(a3)
if(a3 instanceof A.cn)return"\u56db\u820d\u4e94\u5165\u5230\u5206\uff08"+a1.T(a3.e)+"\uff09"
if(a3 instanceof A.cb)return a1.d8(a3)
if(a3 instanceof A.cM){t=a3.e
s=A.J(t)
r=s.k("c(1)").a(a1.gcm())
q=a3.b==="and"?" \u4e14 ":" \u6216 "
return new A.R(t,r,s.k("R<1,c>")).A(0,q)}if(a3 instanceof A.cS){p=a3.e
if(p instanceof A.bG)return a1.K(p.e)+" \u4e0d\u4e3a\u7a7a"
if(p instanceof A.ar)return a1.cA(p)+" \u4e3a\u5426"
return"\u5e76\u975e\uff08"+a1.T(p)+"\uff09"}if(a3 instanceof A.bG)return a1.K(a3.e)+" \u4e3a\u7a7a"
if(a3 instanceof A.cg){o=A.e([],u.s)
for(t=a3.e,s=a3.f,n=0;n<t.length;++n){r=n===0?"\u5982\u679c":"\u5426\u5219\u5982\u679c"
q=a1.T(t[n])
if(!(n<s.length))return A.b(s,n)
B.a.j(o,r+" "+q+"\uff0c\u5219 "+a1.T(s[n]))}B.a.j(o,"\u5426\u5219 "+a1.T(a3.r))
return B.a.A(o,"\uff1b")}if(a3 instanceof A.ca){m=a3.e
l=m instanceof A.ar?B.Q.h(0,m.e):a2
t=A.e([],u.s)
for(s=a3.f,r=a3.r,n=0;n<s.length;++n){q=a1.cj(s[n],l)
if(!(n<r.length))return A.b(r,n)
t.push("\u4e3a "+q+" \u65f6 "+a1.T(r[n]))}s=a3.w
t.push(s==null?"\u5176\u4ed6\u503c\u65f6\u62a5\u9519\uff08\u6ca1\u6709\u5339\u914d\u7684\u5206\u652f\uff09":"\u5176\u4ed6\u503c\u65f6 "+a1.T(s))
return"\u6309 "+a1.K(m)+" \u53d6\u503c\uff1a"+B.a.A(t,"\uff1b")}if(a3 instanceof A.cN){t=a3.e
k=a1.a.a.z.h(0,t)
j=a3.f
i=j instanceof A.ar&&j.e==="grade.key"&&!j.f?"\u5f53\u524d\u5e74\u7ea7":"\u5e74\u7ea7 "+a1.K(j)
h=a3.r
if(h instanceof A.b8&&typeof h.e=="string"){g=k==null?a2:k.e.h(0,h.e)
f=g==null?"\u300c"+A.l(h.e)+"\u300d":"\u300c"+g.b+"\u300d\uff08"+g.a+"\uff09"}else f="\u5217 "+a1.K(h)
s=k==null?a2:k.b
return"\u5e74\u7ea7\u8868\u300c"+(s==null?t:s)+"\u300d\u4e2d"+i+"\u7684"+f+"\uff08\u6ca1\u6709\u8be5\u5e74\u7ea7\u6216\u672a\u586b\u5199\u65f6\u62a5\u9519\uff09"}if(a3 instanceof A.bu)return"\u770b "+a1.K(a3.e)+" \u843d\u5728 "+a1.bL(a3.f)+" \u7684\u54ea\u4e00\u6863\uff08\u5404\u6863\u533a\u95f4\u4e3a [from, to \u6216\u4e0b\u4e00\u6863 from)\uff0c\u6700\u540e\u4e00\u6863\u4e0d\u5199 to \u65f6\u6ca1\u6709\u4e0a\u9650\uff09\uff0c\u53d6\u8be5\u6863\u7684\u300c"+a3.r+"\u300d"
if(a3 instanceof A.bS){t=a3.e
e=a1.bM(t)
s=a3.r
d=s?"\u4ec5\u8d85\u51fa\u90e8\u5206\uff1a\u6bcf\u6863\u8ba1\u5165 from\uff08\u542b\uff09\u5230 to\uff08\u4e0d\u542b\uff0c\u4e0d\u5199 to \u5219\u4e0d\u5c01\u9876\uff09\u533a\u95f4\u5185\u7684\u6570\u91cf \xd7 \u8be5\u6863 add\uff0c\u5404\u6863\u76f8\u52a0":"\u5168\u90e8\u6570\u91cf\uff1a\u6570\u503c\u843d\u5728\u67d0\u6863 [from, to) \u5185\u65f6\uff0c\u5168\u90e8\u6570\u91cf \xd7 \u8be5\u6863 add\uff0c\u591a\u6863\u53e0\u52a0"
p=a3.f
c=a1.e2(p)
r=p instanceof A.aB
if(r)b=a1.bH(p.e)
else b=p instanceof A.aX?"\u4e0b\u5217\u6863\u4f4d":a1.K(p)
if(c==null)a=""
else{r=r?"\u6309\u9ed8\u8ba4\u6863\u4f4d":"\u5373"
a="\uff1b"+r+"\uff1a"+a1.e3(c,s,e,a1.d1(p))}return a1.K(t)+" \u6309 "+b+" \u7d2f\u8fdb\u8ba1\u7b97\uff08"+d+"\uff09"+a}if(a3 instanceof A.bR)return"\u4ece\u7d2f\u8ba1 "+a1.K(a3.e)+" \u8d77\u3001\u957f\u5ea6 "+a1.K(a3.f)+" \u7684\u533a\u95f4\u5206\u6bb5\u8ba1\u4ef7\uff1a\u6bcf\u6bb5\u5355\u4ef7 = "+a1.K(a3.r)+" + \u6bb5\u8d77\u70b9\u5904\u5df2\u8fbe\u5230\u95e8\u69db\uff08\u2265 from\uff0cto \u4e0d\u542b\uff09\u7684\u5404\u6863 add \u4e4b\u548c\uff0c\u533a\u95f4\u53ea\u5728\u4e25\u683c\u843d\u5728\u5176\u4e2d\u7684\u6863\u4f4d\u95e8\u69db\u5904\u62c6\u6bb5\uff0c\u5404\u6bb5\u91d1\u989d\u76f8\u52a0\uff1b\u6863\u4f4d "+a1.bL(a3.w)
if(a3 instanceof A.cp){t=a3.x
a0=a1.bD(t)
return"\u5bf9 "+a1.K(t)+" \u4e2d"+a0.cB(a3.y)+"\uff0c\u6c42 "+a0.K(a3.z)+" \u4e4b\u548c"}if(a3 instanceof A.cD){t=a3.x
a0=a1.bD(t)
return a1.K(t)+" \u4e2d"+a0.cC(a3.y,!0)+"\u7684\u9879\u6570"}if(a3 instanceof A.cE){t=a3.x
a0=a1.bD(t)
return"\u5bf9 "+a1.K(t)+" \u4e2d"+a0.cB(a3.z)+"\uff0c\u6309 "+a0.K(a3.y)+" \u5206\u7ec4\u6c42 "+a0.K(a3.Q)+" \u4e4b\u548c\uff08\u7ed3\u679c\u6309\u952e\u6392\u5e8f\uff09"}if(a3 instanceof A.bn)return"\u628a "+a1.K(a3.e)+" \u7684\u5404\u7ec4\u6570\u91cf\u6309\u5355\u4ef7 "+a1.K(a3.f)+" \u4ece\u4f4e\u5230\u9ad8\uff08\u540c\u4ef7\u6309\u952e\u6392\u5e8f\uff09\u4f9d\u6b21\u6392\u5728\u4ece 0 \u5f00\u59cb\u7684\u6570\u91cf\u8f74\u4e0a\uff0c\u4e0e\u533a\u95f4\u8868 "+a1.bL(a3.r)+" \u6c42\u4ea4\uff08\u533a\u95f4\u5fc5\u987b\u4ece 0 \u8d77\u8fde\u7eed\u8986\u76d6\u5168\u90e8\u6570\u91cf\uff09\uff0c\u6bcf\u6bb5\u91d1\u989d = \u8be5\u6bb5\u6570\u91cf \xd7 "+a1.K(a3.w)+"\uff0c\u5f97\u5230\u5206\u6bb5\u96c6\u5408"
if(a3 instanceof A.aX)return"\u3014"+a1.a.b1(a3.e)+"\u3015"
throw A.a(A.d("E_INTERNAL","\u4e2d\u6587\u56de\u8bd1\u4e0d\u652f\u6301\u8282\u70b9\u300c"+a3.b+"\u300d",a3.a,a2))},
K(a){var t,s,r
u.U.a(a)
t=!0
if(!(a instanceof A.b8))if(!(a instanceof A.ar)){if(!(a instanceof A.aB))if(!(a instanceof A.ba))if(!(a instanceof A.cn))if(!(a instanceof A.aX))if(a instanceof A.bC){s=a.b
s=s==="min"||s==="max"}else s=!1
else s=t
else s=t
else s=t
else s=t
t=s}r=this.T(a)
return t?r:"\uff08"+r+"\uff09"},
cA(a){var t,s,r,q,p,o=this
u.gU.a(a)
t=a.e
if(B.c.X(t,"field.")){s=B.c.V(t,6)
r=o.a.a.Q.h(0,s)
q=B.P.h(0,B.a.gap(s.split(".")))
q.toString
p=r==null?s:"\u300c"+r.d+"\u300d"
return a.f?o.b+q+"\u7684\u81ea\u5b9a\u4e49\u5b57\u6bb5"+p:q+"\u7684\u81ea\u5b9a\u4e49\u5b57\u6bb5"+p}if(!a.f){q=B.A.h(0,t)
return q==null?t:q}if(B.c.X(t,"lines."))return o.b+"\u5df2\u786e\u8ba4\u7684\u5355\u8282\u660e\u7ec6 "+B.c.V(t,6)+" \u7684\u91d1\u989d"
if(B.A.C(t))return o.b+"\u7684"+A.l(B.A.h(0,t))
if(B.c.X(t,"band.")&&!B.S.C(t))return"\u8be5\u6bb5\u6240\u5728\u533a\u95f4\u7684\u300c"+B.c.V(t,5)+"\u300d"
q=B.S.h(0,t)
return q==null?"item."+t:q},
bH(a){var t,s,r
A.w(a)
t=this.a.a.z.h(0,a)
if(t==null)return"\u53c2\u6570 "+a
s=t.c
A:{if("tiers"===s){r="\u6863\u4f4d\u53c2\u6570\u300c"+t.b+"\u300d"
break A}if("grade_columns"===s){r="\u5e74\u7ea7\u8868\u300c"+t.b+"\u300d"
break A}r="\u53c2\u6570\u300c"+t.b+"\u300d"
break A}return r},
d3(a){var t,s,r,q
u.aG.a(a)
t=a.b
s=t==="min"
if(s||t==="max"){t=s?"\u53d6\u8f83\u5c0f\u503c":"\u53d6\u8f83\u5927\u503c"
s=a.e
r=A.J(s)
return t+"\uff08"+new A.R(s,r.k("c(1)").a(this.geo()),r.k("R<1,c>")).A(0,"\uff0c")+"\uff09"}if(t==="-"&&a.e.length===1)return"\u8d1f\u7684 "+this.K(B.a.gaz(a.e))
s=a.e
r=A.J(s)
q=r.k("c(1)").a(this.gcm())
t=B.b1.h(0,t)
t.toString
return new A.R(s,q,r.k("R<1,c>")).A(0,t)},
d8(a){var t,s,r
u.ci.a(a)
t=new A.fo(this)
s=a.e
r=a.f
return A.l(t.$2(s,r))+" "+A.l(B.aN.h(0,a.b))+" "+A.l(t.$2(r,s))},
cj(a,b){u.cZ.a(b)
if(typeof a=="string"&&b!=null&&b.C(a))return A.l(b.h(0,a))+"\uff08"+a+"\uff09"
return this.a.b2(a)},
bD(a){var t,s=a.gab()
A:{if("lessons"===s){t="\u8be5\u8bfe\u6b21"
break A}if("events"===s){t="\u8be5\u4e8b\u4ef6"
break A}if("entries"===s){t="\u8be5\u7ec4"
break A}if("pieces"===s){t="\u8be5\u6bb5"
break A}t="\u8be5\u9879"
break A}return new A.at(this.a,t)},
cC(a,b){var t
if(a instanceof A.b8&&J.H(a.e,!0))return b?"\u5168\u90e8":"\u7684\u5168\u90e8\u9879"
t="\u6ee1\u8db3\u3014"+this.T(a)
return b?t+"\u3015":t+"\u3015\u7684\u5404\u9879"},
cB(a){return this.cC(a,!1)},
bL(a){var t,s,r,q
if(a instanceof A.aB){t=this.a
s=a.e
r=t.a.z.h(0,s)
q=r==null?null:r.w
s=this.bH(s)
return s+(q instanceof A.ae?"\uff08\u9ed8\u8ba4\uff1a"+t.b1(q)+"\uff09":"")}return this.K(a)},
e2(a){var t,s
if(a instanceof A.aX)return a.e
if(a instanceof A.aB){t=this.a.a.z.h(0,a.e)
s=t==null?null:t.w
if(s instanceof A.ae)return s}return null},
d1(a){var t,s
if(a instanceof A.aB){t=this.a.a.z.h(0,a.e)
if(t==null)s=null
else{t=t.f
s=t==null?null:t.h(0,"add")}if((s==null?null:s.a)==="money")return" \u5143"}return""},
e3(a,b,c,d){var t,s,r,q,p,o,n,m,l,k,j,i=a.a
if(i.length===0)return"\u6ca1\u6709\u4efb\u4f55\u6863\uff0c\u7ed3\u679c\u4e3a 0"
t=c.length===0?"\u5355\u4f4d":c
s=A.e([],u.s)
for(r=i.length,q=0;q<i.length;i.length===r||(0,A.i)(i),++q){p=i[q]
o=p.d.h(0,"add")
n=o instanceof A.k?o.B():"\uff08\u7f3a\u5c11 add\uff09"
m=p.a>0?"\u518d":""
l=B.c.cT(p.b.B()+" "+c)
k=p.c
j=k==null?"":B.c.cT(k.B()+" "+c)
if(b){k=j.length===0?"":"\uff08\u81f3 "+j+"\u4e3a\u6b62\uff09"
k="\u8d85\u8fc7 "+l+"\u7684\u90e8\u5206"+k+"\u6bcf"+t+m+"\u52a0 "+n+d}else{k=j.length===0?"":"\u4e14\u4e0d\u8db3 "+j
k="\u8fbe\u5230 "+l+k+"\u65f6\u5168\u90e8\u6570\u91cf\u6bcf"+t+m+"\u52a0 "+n+d}B.a.j(s,k)}return B.a.A(s,"\uff1b")},
bM(a){var t
if(a instanceof A.ar){t=a.e
if(B.c.bP(t,"hours")||B.c.bP(t,"Hours")||B.c.t(t,"priorRegularHours"))return"\u5c0f\u65f6"
if(B.c.bP(t,"minutes"))return"\u5206\u949f"
return""}if(a instanceof A.cp)return this.bM(a.z)
if(a instanceof A.ba)return this.bM(a.f)
return""}}
A.fo.prototype={
$2(a,b){if(a instanceof A.b8&&typeof a.e=="string"&&b instanceof A.ar)return this.a.cj(a.e,B.Q.h(0,b.e))
return this.a.K(a)},
$S:65}
A.dV.prototype={}
A.ae.prototype={
cF(a){var t,s=this.a,r=s.length
if(!(a<r))return A.b(s,a)
t=s[a].c
if(t==null){t=a+1
s=t<r?s[t].b:null}else s=t
return s}}
A.aA.prototype={}
A.aL.prototype={}
A.bJ.prototype={
e8(){var t,s,r,q,p,o,n=A.e([],u.d)
for(t=this.a,s=t.length,r=u.N,q=u.X,p=0;p<t.length;t.length===s||(0,A.i)(t),++p){o=t[p]
n.push(A.j(["key",o.a,"value",o.b],r,q))}return new A.aL(n)}}
A.ah.prototype={
n(a,b){var t,s
u.bL.a(b)
t=this.a
s=b.a
if(t!==s)return B.b.n(t,s)
t=this.b
s=b.b
if(t!==s)return B.b.n(t,s)
return B.b.n(this.c,b.c)},
ea(a){var t=a.n(0,this)
if(t===0)return"none"
if(t<0)return"downgrade"
if(a.a!==this.a)return"major"
if(a.b!==this.b)return"minor"
return"patch"},
p(a){return""+this.a+"."+this.b+"."+this.c},
$ia3:1}
A.h9.prototype={
$2(a,b){var t,s,r,q
u.C.a(b)
t=A.o(u.N,u.X)
for(s=u.f.a(a).gL(),s=s.gv(s);s.m();){r=s.gq()
q=r.a
if(!b.t(0,q))t.i(0,q,r.b)}return t},
$S:66}
A.h8.prototype={
$1(a){var t,s,r,q,p,o,n,m,l=this.a,k=l.$2(a,B.ae)
for(t=u.j,s=u.d,r=0;r<2;++r){q=B.aA[r]
p=k.h(0,q)
if(t.b(p)){o=A.e([],s)
for(n=p.length,m=0;m<p.length;p.length===n||(0,A.i)(p),++m)o.push(l.$2(p[m],B.de))
k.i(0,q,o)}}return k},
$S:6}
A.h6.prototype={
$1(a){var t=this.a.$2(a,B.dN)
if(typeof t.h(0,"reason")=="string")t.cN(0,"reason")
return t},
$S:6}
A.h7.prototype={
$1(a){var t,s,r,q=[]
for(u.W.a(a),t=a.length,s=this.a,r=0;r<a.length;a.length===t||(0,A.i)(a),++r)q.push(s.$1(a[r]))
return q},
$S:68}
A.hq.prototype={
$1(a){return A.mR(A.w(a))},
$S:1};(function aliases(){var t=J.br.prototype
t.cZ=t.p})();(function installTearOffs(){var t=hunkHelpers._static_2,s=hunkHelpers._instance_1i,r=hunkHelpers.installStaticTearOff,q=hunkHelpers._instance_1u
t(J,"m9","kZ",69)
s(A.m.prototype,"gb7","t",4)
s(A.cf.prototype,"gb7","t",4)
r(A,"mD",1,null,["$3$onError$radix","$1"],["aF",function(a){return A.aF(a,null,null)}],70,0)
t(A,"io","lD",47)
var p
q(p=A.at.prototype,"geo","T",13)
q(p,"gcm","K",13)})();(function inheritance(){var t=hunkHelpers.mixin,s=hunkHelpers.inherit,r=hunkHelpers.inheritMany
s(A.t,null)
r(A.t,[A.hL,J.dz,A.cY,J.cB,A.S,A.f8,A.p,A.au,A.cO,A.bV,A.d5,A.ce,A.aw,A.cC,A.bi,A.bc,A.fa,A.eH,A.bp,A.ck,A.eC,A.b6,A.P,A.b5,A.bI,A.d8,A.cr,A.dT,A.e5,A.fh,A.fX,A.aM,A.e2,A.e8,A.aN,A.e3,A.bY,A.aU,A.dt,A.fY,A.a1,A.dI,A.d_,A.fn,A.ew,A.dy,A.M,A.b9,A.al,A.f0,A.be,A.dZ,A.bU,A.bb,A.dO,A.b2,A.e0,A.bg,A.ej,A.ac,A.es,A.a8,A.cq,A.bO,A.I,A.dw,A.dv,A.B,A.ev,A.b3,A.ct,A.a2,A.e6,A.bh,A.bl,A.fg,A.fk,A.fp,A.du,A.aK,A.dE,A.dH,A.eJ,A.bf,A.aD,A.cZ,A.dN,A.dK,A.eW,A.bQ,A.bD,A.cU,A.eV,A.cd,A.bN,A.dJ,A.k,A.e_,A.ft,A.aC,A.e7,A.at,A.dV,A.ae,A.aA,A.aL,A.bJ,A.ah])
r(J.dz,[J.dB,J.cG,J.cI,J.ci,J.cj,J.ch,J.bq])
r(J.cI,[J.br,J.y,A.bM,A.cQ])
r(J.br,[J.dL,J.bT,J.b4])
s(J.dA,A.cY)
s(J.ez,J.y)
r(J.ch,[J.cF,J.dC])
r(A.S,[A.cK,A.d2,A.dD,A.dX,A.dQ,A.e1,A.dm,A.aS,A.d3,A.dW,A.co,A.ds])
r(A.p,[A.L,A.bL,A.V,A.bW,A.bX,A.dY,A.e4,A.bk])
r(A.L,[A.a0,A.O,A.ad,A.a7])
r(A.a0,[A.d0,A.R,A.bP])
s(A.bE,A.bL)
r(A.aw,[A.bw,A.c_])
r(A.bw,[A.aa,A.cu,A.c0])
r(A.c_,[A.bx,A.db])
s(A.C,A.cC)
r(A.bc,[A.cc,A.dc])
r(A.cc,[A.m,A.cf])
s(A.cT,A.d2)
r(A.bp,[A.dp,A.dq,A.dU,A.hm,A.ho,A.eF,A.ff,A.hl,A.f5,A.f1,A.eo,A.eq,A.el,A.em,A.en,A.ek,A.ha,A.hb,A.hc,A.h3,A.h2,A.et,A.hi,A.hg,A.hh,A.hf,A.ey,A.hz,A.hA,A.hB,A.hu,A.hv,A.hw,A.hy,A.h1,A.eQ,A.eL,A.eM,A.eN,A.eO,A.eK,A.ht,A.fs,A.eZ,A.f_,A.eX,A.eY,A.eU,A.eT,A.fL,A.fM,A.fx,A.fQ,A.fJ,A.fI,A.fK,A.fF,A.fB,A.h0,A.fU,A.fV,A.fT,A.fS,A.h8,A.h6,A.h7,A.hq])
r(A.dU,[A.dS,A.c9])
s(A.aJ,A.ck)
r(A.dq,[A.eA,A.hn,A.eG,A.fe,A.f7,A.f6,A.f2,A.ep,A.he,A.Y,A.ee,A.ef,A.hx,A.fl,A.fm,A.eP,A.fj,A.fR,A.fo,A.h9])
s(A.cJ,A.aJ)
r(A.cQ,[A.dF,A.cl])
s(A.d9,A.cl)
s(A.da,A.d9)
s(A.cP,A.da)
r(A.cP,[A.dG,A.cR])
s(A.dd,A.e1)
s(A.bj,A.dc)
s(A.fc,A.dt)
r(A.aS,[A.cW,A.dx])
r(A.dp,[A.f3,A.f4,A.f9,A.er,A.ex,A.eg,A.fN,A.fO,A.fP,A.fu,A.fv,A.fw,A.fD,A.fE,A.fC,A.fG,A.fH,A.fy,A.fz,A.fA])
r(A.B,[A.b8,A.ar,A.aB,A.ba,A.bC,A.cn,A.cb,A.cM,A.cS,A.bG,A.cg,A.ca,A.cN,A.bu,A.bS,A.bR,A.dr,A.bn,A.aX])
r(A.dr,[A.cp,A.cD,A.cE])
t(A.d9,A.aU)
t(A.da,A.ce)})()
var v={G:typeof self!="undefined"?self:globalThis,typeUniverse:{eC:new Map(),tR:{},eT:{},tPV:{},sEA:[]},mangledGlobalNames:{q:"int",jI:"double",aG:"num",c:"String",z:"bool",b9:"Null",Q:"List",t:"Object",x:"Map",ao:"JSObject"},mangledNames:{},types:["x<c,t?>()","c(c)","z(aD)","z(b3)","z(t?)","~()","x<c,t?>(t?)","k?()","q(x<c,t?>,x<c,t?>)","I(c)","B(b2)","x<c,t?>(Q<x<c,t?>>)","z(x<c,t?>)","c(B)","z(b2)","~(z,c)","@(c)","~(t?,t?)","z(t)","~(c,c,c,c,c)","~(B)","~(aK)","z(B)","q(q,q)","z(a8)","Q<M<c,x<c,t?>>>(aA)","z(c)","c(c,x<c,c>)","c(aV)","q(q,B)","c?(B)","q(q)","q(+key,price,quantity(c,k,k),+key,price,quantity(c,k,k))","k(k,+key,price,quantity(c,k,k))","k()","~(c,c,Q<I>[x<c,t?>])","z(ac)","I(ac)","z(aC)","ah(b3)","ah(ah,ah)","q(bl,bl)","q(bh,bh)","q(bf,bf)","k?(c)","x<c,t?>(c)","k(c)","q(aD,aD)","c(aK)","z(aK)","~(c)","q(M<c,q>,M<c,q>)","@(@)","q(be,be)","x<c,k>(c)","c?()","~(ae)","k(k,k)","x<c,t?>(c,q{noShow:z,student:c,type:c})","k(x<c,t?>)","@(@,c)","x<c,t?>(q)","c(bD)","c(M<c,bQ>)","c(q)","c(B,B)","x<c,t?>(t?,aq<c>)","B(q[bg?])","Q<t?>(t?)","q(@,@)","q(c{onError:q(c)?,radix:q?})","z(cd)"],interceptorsByTag:null,leafTags:null,arrayRti:Symbol("$ti"),rttc:{"2;":(a,b)=>c=>c instanceof A.aa&&a.b(c.a)&&b.b(c.b),"2;branch,lines":(a,b)=>c=>c instanceof A.cu&&a.b(c.a)&&b.b(c.b),"2;firstFrom,value":(a,b)=>c=>c instanceof A.c0&&a.b(c.a)&&b.b(c.b),"3;customRate,name,version":(a,b,c)=>d=>d instanceof A.bx&&a.b(d.a)&&b.b(d.b)&&c.b(d.c),"3;key,price,quantity":(a,b,c)=>d=>d instanceof A.db&&a.b(d.a)&&b.b(d.b)&&c.b(d.c)}}
A.lM(v.typeUniverse,JSON.parse('{"dL":"br","bT":"br","b4":"br","ng":"bM","dB":{"z":[],"af":[]},"cG":{"b9":[],"af":[]},"cI":{"ao":[]},"br":{"ao":[]},"y":{"Q":["1"],"L":["1"],"ao":[],"p":["1"]},"dA":{"cY":[]},"ez":{"y":["1"],"Q":["1"],"L":["1"],"ao":[],"p":["1"]},"cB":{"W":["1"]},"ch":{"aG":[],"a3":["aG"]},"cF":{"q":[],"aG":[],"a3":["aG"],"af":[]},"dC":{"aG":[],"a3":["aG"],"af":[]},"bq":{"c":[],"a3":["c"],"eS":[],"af":[]},"cK":{"S":[]},"L":{"p":["1"]},"a0":{"L":["1"],"p":["1"]},"d0":{"a0":["1"],"L":["1"],"p":["1"],"a0.E":"1","p.E":"1"},"au":{"W":["1"]},"bL":{"p":["2"],"p.E":"2"},"bE":{"bL":["1","2"],"L":["2"],"p":["2"],"p.E":"2"},"cO":{"W":["2"]},"R":{"a0":["2"],"L":["2"],"p":["2"],"a0.E":"2","p.E":"2"},"V":{"p":["1"],"p.E":"1"},"bV":{"W":["1"]},"bW":{"p":["1"],"p.E":"1"},"d5":{"W":["1"]},"bP":{"a0":["1"],"L":["1"],"p":["1"],"a0.E":"1","p.E":"1"},"aa":{"bw":[],"aw":[]},"cu":{"bw":[],"aw":[]},"c0":{"bw":[],"aw":[]},"bx":{"c_":[],"aw":[]},"db":{"c_":[],"aw":[]},"cC":{"x":["1","2"]},"C":{"cC":["1","2"],"x":["1","2"]},"bX":{"p":["1"],"p.E":"1"},"bi":{"W":["1"]},"cc":{"bc":["1"],"aq":["1"],"L":["1"],"p":["1"]},"m":{"cc":["1"],"bc":["1"],"aq":["1"],"L":["1"],"p":["1"]},"cf":{"cc":["1"],"bc":["1"],"aq":["1"],"L":["1"],"p":["1"]},"cT":{"S":[]},"dD":{"S":[]},"dX":{"S":[]},"bp":{"bF":[]},"dp":{"bF":[]},"dq":{"bF":[]},"dU":{"bF":[]},"dS":{"bF":[]},"c9":{"bF":[]},"dQ":{"S":[]},"aJ":{"ck":["1","2"],"hN":["1","2"],"x":["1","2"]},"O":{"L":["1"],"p":["1"],"p.E":"1"},"b6":{"W":["1"]},"ad":{"L":["1"],"p":["1"],"p.E":"1"},"P":{"W":["1"]},"a7":{"L":["M<1,2>"],"p":["M<1,2>"],"p.E":"M<1,2>"},"b5":{"W":["M<1,2>"]},"cJ":{"aJ":["1","2"],"ck":["1","2"],"hN":["1","2"],"x":["1","2"]},"bw":{"aw":[]},"c_":{"aw":[]},"bI":{"lc":[],"eS":[]},"d8":{"cX":[],"aV":[]},"dY":{"p":["cX"],"p.E":"cX"},"cr":{"W":["cX"]},"dT":{"aV":[]},"e4":{"p":["aV"],"p.E":"aV"},"e5":{"W":["aV"]},"bM":{"ao":[],"af":[]},"cQ":{"ao":[]},"dF":{"ao":[],"af":[]},"cl":{"cH":["1"],"ao":[]},"cP":{"aU":["q"],"Q":["q"],"cH":["q"],"L":["q"],"ao":[],"p":["q"],"ce":["q"]},"dG":{"hZ":[],"aU":["q"],"Q":["q"],"cH":["q"],"L":["q"],"ao":[],"p":["q"],"ce":["q"],"af":[],"aU.E":"q"},"cR":{"i_":[],"aU":["q"],"Q":["q"],"cH":["q"],"L":["q"],"ao":[],"p":["q"],"ce":["q"],"af":[],"aU.E":"q"},"e1":{"S":[]},"dd":{"S":[]},"aN":{"W":["1"]},"bk":{"p":["1"],"p.E":"1"},"bj":{"bc":["1"],"iQ":["1"],"aq":["1"],"L":["1"],"p":["1"]},"bY":{"W":["1"]},"ck":{"x":["1","2"]},"bc":{"aq":["1"],"L":["1"],"p":["1"]},"dc":{"bc":["1"],"aq":["1"],"L":["1"],"p":["1"]},"ei":{"a3":["ei"]},"q":{"aG":[],"a3":["aG"]},"Q":{"L":["1"],"p":["1"]},"aG":{"a3":["aG"]},"cX":{"aV":[]},"aq":{"L":["1"],"p":["1"]},"c":{"a3":["c"],"eS":[]},"a1":{"ei":[],"a3":["ei"]},"dm":{"S":[]},"d2":{"S":[]},"aS":{"S":[]},"cW":{"S":[]},"dx":{"S":[]},"d3":{"S":[]},"dW":{"S":[]},"co":{"S":[]},"ds":{"S":[]},"dI":{"S":[]},"d_":{"S":[]},"dy":{"S":[]},"a8":{"a3":["a8"]},"cq":{"a3":["cq"]},"bO":{"a3":["bO"]},"b8":{"B":[]},"ar":{"B":[]},"aB":{"B":[]},"ba":{"B":[]},"bC":{"B":[]},"cn":{"B":[]},"cb":{"B":[]},"cM":{"B":[]},"cS":{"B":[]},"bG":{"B":[]},"cg":{"B":[]},"ca":{"B":[]},"cN":{"B":[]},"bu":{"B":[]},"bS":{"B":[]},"bR":{"B":[]},"dr":{"B":[]},"cp":{"B":[]},"cD":{"B":[]},"cE":{"B":[]},"bn":{"B":[]},"aX":{"B":[]},"k":{"a3":["k"]},"ah":{"a3":["ah"]},"i_":{"Q":["q"],"L":["q"],"p":["q"]},"hZ":{"Q":["q"],"L":["q"],"p":["q"]}}'))
A.lL(v.typeUniverse,JSON.parse('{"L":1,"cl":1,"dc":1,"dt":2}'))
var u=(function rtii(){var t=A.ai
return{aG:t("bC"),A:t("bD"),e8:t("a3<@>"),ci:t("cb"),n:t("b2"),w:t("C<c,c>"),z:t("C<c,t?>"),M:t("m<c>"),B:t("ac"),gw:t("L<@>"),bU:t("S"),t:t("b3"),U:t("B"),k:t("cd"),Z:t("bF"),hf:t("p<@>"),eX:t("y<b2>"),gr:t("y<ac>"),cH:t("y<b3>"),D:t("y<dw>"),I:t("y<B>"),a:t("y<aK>"),g:t("y<dE>"),ab:t("y<a8>"),gS:t("y<M<c,k>>"),a_:t("y<M<c,x<c,t?>>>"),ez:t("y<x<c,t>>"),gE:t("y<x<c,c>>"),d:t("y<x<c,t?>>"),d7:t("y<x<c,k?>>"),fy:t("y<x<c,c?>>"),H:t("y<t>"),fd:t("y<dH>"),_:t("y<k>"),ev:t("y<+firstFrom,value(z,k)>"),dE:t("y<+key,price,quantity(c,k,k)>"),F:t("y<dN>"),c:t("y<bb>"),J:t("y<I>"),fx:t("y<aC>"),s:t("y<c>"),c_:t("y<dV>"),ag:t("y<be>"),b9:t("y<bf>"),gb:t("y<bh>"),cc:t("y<e6>"),bf:t("y<bl>"),dU:t("y<a2>"),o:t("y<@>"),Y:t("y<q>"),v:t("cG"),m:t("ao"),Q:t("b4"),aU:t("cH<@>"),R:t("aK"),dh:t("Q<a8>"),d3:t("Q<x<c,t>>"),x:t("Q<x<c,t?>>"),ew:t("Q<t>"),aX:t("Q<I>"),h:t("Q<c>"),j:t("Q<@>"),W:t("Q<t?>"),l:t("a8"),e2:t("M<c,k>"),bj:t("M<c,bQ>"),cK:t("M<c,q>"),er:t("M<c,x<c,t?>>"),h6:t("x<c,t>"),q:t("x<c,k>"),L:t("x<c,c>"),r:t("x<@,@>"),cf:t("x<c,aq<c>>"),f:t("x<c,t?>"),bt:t("R<c,q>"),P:t("b9"),K:t("t"),bL:t("ah"),cy:t("cU"),co:t("bO"),G:t("k"),gT:t("nl"),bQ:t("+()"),eb:t("+key,price,quantity(c,k,k)"),e:t("cX"),bJ:t("bP<c>"),eq:t("aC"),cQ:t("bQ"),b8:t("cZ"),C:t("aq<c>"),bS:t("aq<z>"),cJ:t("aq<q>"),gQ:t("aq<t?>"),N:t("c"),f6:t("c(aV)"),E:t("c(q)"),da:t("ae"),dm:t("af"),ak:t("bT"),cP:t("cq"),gU:t("ar"),aP:t("V<x<c,t?>>"),af:t("be"),cl:t("a1"),g0:t("e_"),dN:t("e0"),eS:t("bf"),fU:t("bh"),T:t("aD"),b7:t("bk<B>"),e_:t("bl"),y:t("z"),cS:t("z(x<c,t?>)"),fS:t("z(aD)"),i:t("jI"),cp:t("@"),S:t("q"),e4:t("q(c)"),eH:t("iK<b9>?"),an:t("ao?"),gq:t("Q<t?>?"),cZ:t("x<c,c>?"),b:t("x<c,t?>?"),X:t("t?"),bK:t("t?()"),V:t("k?"),u:t("c?"),ey:t("c(aV)?"),O:t("e3?"),fQ:t("z?"),cD:t("jI?"),gs:t("q?"),ck:t("q(c)?"),cg:t("aG?"),p:t("aG"),ge:t("~()")}})();(function constants(){var t=hunkHelpers.makeConstList
B.as=J.dz.prototype
B.a=J.y.prototype
B.b=J.cF.prototype
B.q=J.ch.prototype
B.c=J.bq.prototype
B.at=J.b4.prototype
B.au=J.cI.prototype
B.b3=A.cR.prototype
B.a0=J.dL.prototype
B.J=J.bT.prototype
B.m=new A.dy()
B.K=function getTagFallback(o) {
  var s = Object.prototype.toString.call(o);
  return s.substring(8, s.length - 1);
}
B.ak=function() {
  var toStringFunction = Object.prototype.toString;
  function getTag(o) {
    var s = toStringFunction.call(o);
    return s.substring(8, s.length - 1);
  }
  function getUnknownTag(object, tag) {
    if (/^HTML[A-Z].*Element$/.test(tag)) {
      var name = toStringFunction.call(object);
      if (name == "[object Object]") return null;
      return "HTMLElement";
    }
  }
  function getUnknownTagGenericBrowser(object, tag) {
    if (object instanceof HTMLElement) return "HTMLElement";
    return getUnknownTag(object, tag);
  }
  function prototypeForTag(tag) {
    if (typeof window == "undefined") return null;
    if (typeof window[tag] == "undefined") return null;
    var constructor = window[tag];
    if (typeof constructor != "function") return null;
    return constructor.prototype;
  }
  function discriminator(tag) { return null; }
  var isBrowser = typeof HTMLElement == "function";
  return {
    getTag: getTag,
    getUnknownTag: isBrowser ? getUnknownTagGenericBrowser : getUnknownTag,
    prototypeForTag: prototypeForTag,
    discriminator: discriminator };
}
B.ap=function(getTagFallback) {
  return function(hooks) {
    if (typeof navigator != "object") return hooks;
    var userAgent = navigator.userAgent;
    if (typeof userAgent != "string") return hooks;
    if (userAgent.indexOf("DumpRenderTree") >= 0) return hooks;
    if (userAgent.indexOf("Chrome") >= 0) {
      function confirm(p) {
        return typeof window == "object" && window[p] && window[p].name == p;
      }
      if (confirm("Window") && confirm("HTMLElement")) return hooks;
    }
    hooks.getTag = getTagFallback;
  };
}
B.al=function(hooks) {
  if (typeof dartExperimentalFixupGetTag != "function") return hooks;
  hooks.getTag = dartExperimentalFixupGetTag(hooks.getTag);
}
B.ao=function(hooks) {
  if (typeof navigator != "object") return hooks;
  var userAgent = navigator.userAgent;
  if (typeof userAgent != "string") return hooks;
  if (userAgent.indexOf("Firefox") == -1) return hooks;
  var getTag = hooks.getTag;
  var quickMap = {
    "BeforeUnloadEvent": "Event",
    "DataTransfer": "Clipboard",
    "GeoGeolocation": "Geolocation",
    "Location": "!Location",
    "WorkerMessageEvent": "MessageEvent",
    "XMLDocument": "!Document"};
  function getTagFirefox(o) {
    var tag = getTag(o);
    return quickMap[tag] || tag;
  }
  hooks.getTag = getTagFirefox;
}
B.an=function(hooks) {
  if (typeof navigator != "object") return hooks;
  var userAgent = navigator.userAgent;
  if (typeof userAgent != "string") return hooks;
  if (userAgent.indexOf("Trident/") == -1) return hooks;
  var getTag = hooks.getTag;
  var quickMap = {
    "BeforeUnloadEvent": "Event",
    "DataTransfer": "Clipboard",
    "HTMLDDElement": "HTMLElement",
    "HTMLDTElement": "HTMLElement",
    "HTMLPhraseElement": "HTMLElement",
    "Position": "Geoposition"
  };
  function getTagIE(o) {
    var tag = getTag(o);
    var newTag = quickMap[tag];
    if (newTag) return newTag;
    if (tag == "Object") {
      if (window.DataView && (o instanceof window.DataView)) return "DataView";
    }
    return tag;
  }
  function prototypeForTagIE(tag) {
    var constructor = window[tag];
    if (constructor == null) return null;
    return constructor.prototype;
  }
  hooks.getTag = getTagIE;
  hooks.prototypeForTag = prototypeForTagIE;
}
B.am=function(hooks) {
  var getTag = hooks.getTag;
  var prototypeForTag = hooks.prototypeForTag;
  function getTagFixed(o) {
    var tag = getTag(o);
    if (tag == "Document") {
      if (!!o.xmlVersion) return "!Document";
      return "!HTMLDocument";
    }
    return tag;
  }
  function prototypeForTagFixed(tag) {
    if (tag == "Document") return null;
    return prototypeForTag(tag);
  }
  hooks.getTag = getTagFixed;
  hooks.prototypeForTag = prototypeForTagFixed;
}
B.L=function(hooks) { return hooks; }

B.aq=new A.dI()
B.o=new A.f8()
B.d=new A.fc()
B.ar=new A.du(262144,5000,32,50,100,30,200,2e5,1e4)
B.av=t([1116352408,1899447441,3049323471,3921009573,961987163,1508970993,2453635748,2870763221,3624381080,310598401,607225278,1426881987,1925078388,2162078206,2614888103,3248222580,3835390401,4022224774,264347078,604807628,770255983,1249150122,1555081692,1996064986,2554220882,2821834349,2952996808,3210313671,3336571891,3584528711,113926993,338241895,666307205,773529912,1294757372,1396182291,1695183700,1986661051,2177026350,2456956037,2730485921,2820302411,3259730800,3345764771,3516065817,3600352804,4094571909,275423344,430227734,506948616,659060556,883997877,958139571,1322822218,1537002063,1747873779,1955562222,2024104815,2227730452,2361852424,2428436474,2756734187,3204031479,3329325298],u.Y)
B.cM=new A.aa(null,null)
B.aw=t([B.cM],A.ai("y<+(b9,b9)>"))
B.M=t(["\u4e00","\u4e8c","\u4e09","\u56db","\u4e94","\u516d","\u65e5"],u.s)
B.cL=new A.aa("new_sign",!0)
B.cK=new A.aa("new_sign",!1)
B.cJ=new A.aa("expand",!0)
B.cI=new A.aa("expand",!1)
B.ax=t([B.cL,B.cK,B.cJ,B.cI],A.ai("y<+(c,z)>"))
B.ay=t(["below","equal","above"],u.s)
B.az=t([1779033703,3144134277,1013904242,2773480762,1359893119,2600822924,528734635,1541459225],u.Y)
B.aA=t(["columns","fields"],u.s)
B.aD=t([],u.D)
B.k=t([],u.I)
B.aB=t([],u.g)
B.aC=t([],u.F)
B.w=t([],u.J)
B.p=t([],u.s)
B.h=t([],u.o)
B.n=t([],A.ai("y<t?>"))
B.aF=t(["newSignConverted","newSignUnconverted","expandConverted","expandUnconverted"],u.s)
B.N=t([31,28,31,30,31,30,31,31,30,31,30,31],u.Y)
B.r=t(["monday","tuesday","wednesday","thursday","friday","saturday","sunday"],u.s)
B.aG=t(["keep_legacy","user_package"],u.s)
B.aH=t([null],A.ai("y<c?>"))
B.aI=t(["pricingVersion","redeemAs"],u.s)
B.aJ=t(["s1","s2"],u.s)
B.aK=t(["tests","translation"],u.s)
B.aL=new A.a8(2026,1,1)
B.aM=new A.a8(2028,12,31)
B.bY={"==":0,"!=":1,">":2,">=":3,"<":4,"<=":5}
B.aN=new A.C(B.bY,["\uff1d","\u2260",">","\u2265","<","\u2264"],u.w)
B.bg={"official.grade-hourly":0,"official.grade-hourly-overtime":1,"official.wenxiaoxing-parttime":2,"official.ruixue":3}
B.cN=new A.bx(!0,"\u5e74\u7ea7\u65f6\u85aa","1.0.0")
B.cP=new A.bx(!0,"\u5e74\u7ea7\u65f6\u85aa + \u8d85\u8bfe\u65f6","1.0.0")
B.cO=new A.bx(!1,"\u6587\u5c0f\u661f\uff08\u517c\u804c\uff09","1.0.0")
B.cQ=new A.bx(!1,"\u777f\u5b66","1.0.0")
B.z=new A.C(B.bg,[B.cN,B.cP,B.cO,B.cQ],A.ai("C<c,+customRate,name,version(z,c,c)>"))
B.X={base:0,adjustment:1,deduction:2,reversal:3}
B.aO=new A.C(B.X,["\u666e\u901a\u660e\u7ec6\uff0c\u4e0d\u5f97\u4e3a\u8d1f","\u8c03\u6574\uff0c\u5141\u8bb8\u4e3a\u8d1f","\u6263\u6b3e\uff0c\u5141\u8bb8\u4e3a\u8d1f","\u51b2\u9500\uff0c\u5141\u8bb8\u4e3a\u8d1f"],u.w)
B.bs={"lesson.id":0,"lesson.type":1,"lesson.noShow":2,"lesson.minutes":3,"lesson.hours":4,"lesson.date":5,"lesson.weekday":6,"lesson.startTime":7,"lesson.timezone":8,"lesson.utc":9,"lesson.rewardHours":10,"lesson.institutionId":11,"grade.key":12,"grade.label":13,"student.id":14,"student.customHourlyRate":15,"student.priorRegularHours":16,"student.priorRegularHoursHere":17,"student.priorRegularHoursGroup":18,"trial.kind":19,"trial.converted":20,"institution.id":21,"event.id":22,"event.type":23,"event.date":24,"obligation.id":25,"obligation.unit":26,"obligation.total":27,"obligation.remaining":28,"obligation.createdDate":29,"obligation.triggerCount":30,"obligation.redeemedCount":31,"period.key":32,"period.start":33,"period.end":34,"period.type":35,"period.timezone":36,"period.lessons":37,"period.groupLessons":38,"period.events":39,"month.key":40,"month.lessons":41,"group.id":42,normalAmount:43,regularAmount:44}
B.A=new A.C(B.bs,["\u8bfe\u6b21 ID","\u8bfe\u578b","\u662f\u5426\u9e3d\u5b50\u8bfe","\u65f6\u957f\uff08\u5206\u949f\uff09","\u8bfe\u65f6\uff08\u5c0f\u65f6\uff09","\u4e0a\u8bfe\u65e5\u671f","\u661f\u671f\u51e0\uff081 \u4e3a\u661f\u671f\u4e00\uff09","\u5f00\u59cb\u65f6\u95f4","\u8bfe\u6b21\u65f6\u533a","\u4e0a\u8bfe\u65f6\u523b\uff08UTC\uff09","\u5956\u52b1\u8bfe\u65f6","\u8bfe\u6b21\u6240\u5c5e\u673a\u6784 ID","\u5e74\u7ea7\u4ee3\u53f7","\u5e74\u7ea7\u540d\u79f0","\u5b66\u751f ID","\u5b66\u751f\u81ea\u5b9a\u4e49\u65f6\u85aa","\u672c\u8282\u8bfe\u4e4b\u524d\u8be5\u751f\u7684\u7d2f\u8ba1\u6b63\u5f0f\u8bfe\u65f6\uff08\u4e0d\u5206\u673a\u6784\uff09","\u672c\u8282\u8bfe\u4e4b\u524d\u8be5\u751f\u5728\u672c\u673a\u6784\u7684\u7d2f\u8ba1\u6b63\u5f0f\u8bfe\u65f6","\u672c\u8282\u8bfe\u4e4b\u524d\u8be5\u751f\u5728\u672c\u8ba1\u85aa\u7ec4\u7684\u7d2f\u8ba1\u6b63\u5f0f\u8bfe\u65f6","\u8bd5\u542c\u7c7b\u578b","\u8bd5\u542c\u662f\u5426\u5df2\u8f6c\u5316","\u673a\u6784 ID","\u4e8b\u4ef6 ID","\u4e8b\u4ef6\u7c7b\u578b","\u4e8b\u4ef6\u65e5\u671f","\u6743\u76ca ID","\u6743\u76ca\u5355\u4f4d","\u6743\u76ca\u603b\u91cf","\u6743\u76ca\u5269\u4f59\u91cf","\u6743\u76ca\u521b\u5efa\u65e5\u671f","\u6743\u76ca\u5df2\u89e6\u53d1\u6b21\u6570","\u6743\u76ca\u5df2\u5151\u73b0\u671f\u6570","\u671f\u95f4\u6807\u8bc6","\u671f\u95f4\u5f00\u59cb\u65e5","\u671f\u95f4\u7ed3\u675f\u65e5\uff08\u4e0d\u542b\uff09","\u671f\u95f4\u7c7b\u578b","\u671f\u95f4\u65f6\u533a","\u672c\u671f\u95f4\u672c\u673a\u6784\u7684\u8bfe\u6b21","\u672c\u671f\u95f4\u672c\u8ba1\u85aa\u7ec4\u7684\u8bfe\u6b21","\u672c\u671f\u95f4\u7684\u4e1a\u52a1\u4e8b\u4ef6","\u6708\u4efd","\u5f53\u6708\u8bfe\u6b21","\u8ba1\u85aa\u7ec4 ID","\u8fd9\u8282\u8bfe\u6309\u672c\u8bfe\u578b\u6b63\u5e38\u4e0a\u8bfe\u7684\u91d1\u989d","\u8fd9\u8282\u8bfe\u6309\u6b63\u5f0f\u8bfe\u5206\u652f\u8ba1\u7b97\u7684\u91d1\u989d"],u.w)
B.b6={cancel:0,keep:1,forfeit:2,reverse:3}
B.t=new A.C(B.b6,["\u53d6\u6d88","\u4fdd\u7559","\u4f5c\u5e9f","\u51b2\u9500"],u.w)
B.bp={below:0,equal:1,above:2}
B.aP=new A.C(B.bp,["\u4f4e\u4e8e","\u6070\u597d\u7b49\u4e8e","\u9ad8\u4e8e"],u.w)
B.W={realtime:0,lock_on_settle:1,lock_on_period_end:2}
B.aQ=new A.C(B.W,["\u5b9e\u65f6\u8ba1\u7b97\uff0c\u4e0d\u7ed3\u7b97\u9501\u5b9a","\u7ed3\u7b97\u540e\u9501\u5b9a","\u671f\u95f4\u7ed3\u675f\u5e76\u8fc7\u5bbd\u9650\u5929\u6570\u540e\u7531\u670d\u52a1\u5668\u9501\u5b9a"],u.w)
B.bA={onSourceDeleted:0,onStudentMoved:1,onRuleUpgrade:2,onExpired:3,onSettled:4}
B.bP={cancel:0,keep:1}
B.a5=new A.m(B.bP,2,u.M)
B.c2={keep:0,cancel:1}
B.dW=new A.m(B.c2,2,u.M)
B.bU={forfeit:0}
B.ds=new A.m(B.bU,1,u.M)
B.c3={keep:0,reverse:1}
B.di=new A.m(B.c3,2,u.M)
B.aR=new A.C(B.bA,[B.a5,B.a5,B.dW,B.ds,B.di],A.ai("C<c,aq<c>>"))
B.ci={money:0,hours:1,percent:2,number:3}
B.O=new A.C(B.ci,[2,4,4,6],A.ai("C<c,q>"))
B.bx={junior_high:0,senior_1:1,senior_2:2,senior_3:3}
B.aS=new A.C(B.bx,["\u521d\u4e2d","\u9ad8\u4e00","\u9ad8\u4e8c","\u9ad8\u4e09"],u.w)
B.Z={student:0,lesson:1,institution:2,period:3}
B.P=new A.C(B.Z,["\u5b66\u751f","\u8bfe\u6b21","\u673a\u6784","\u7ed3\u7b97\u671f\u95f4"],u.w)
B.bu={"institution.id":0}
B.aT=new A.C(B.bu,[null],u.z)
B.cx={"\u6587\u5c0f\u661f":0,"\u777f\u5b66":1,"\u777f\u5b66\u6559\u80b2":2}
B.aU=new A.C(B.cx,["inst-default","inst-ruixue","inst-ruixue"],u.w)
B.bv={"lesson.type":0,"trial.kind":1}
B.D={regular:0,trial:1,conversion_reward:2}
B.R=new A.C(B.D,["\u6b63\u5f0f\u8bfe","\u8bd5\u542c\u8bfe","\u8f6c\u5316\u5956\u52b1\u8bfe"],u.w)
B.a_={new_sign:0,expand:1}
B.aZ=new A.C(B.a_,["\u65b0\u7b7e","\u6269\u79d1"],u.w)
B.Q=new A.C(B.bv,[B.R,B.aZ],A.ai("C<c,x<c,c>>"))
B.bC={format:0,tests:1,translation:2,semantic:3,version:4,trial:5}
B.aV=new A.C(B.bC,["\u7b2c\u4e00\u9053\uff1a\u683c\u5f0f\u4e0e\u9759\u6001\u68c0\u67e5","\u7b2c\u4e8c\u9053\uff1a\u6d4b\u8bd5\u6837\u4f8b\u4e0e\u8986\u76d6\u68c0\u67e5","\u7b2c\u4e09\u9053\uff1a\u4e2d\u6587\u56de\u8bd1","\u5e73\u53f0\u8bed\u4e49\u6d4b\u8bd5\u96c6","\u7248\u672c\u89c4\u5219","\u7b2c\u56db\u9053\uff1a\u8bd5\u7b97"],u.w)
B.aW=new A.C(B.D,["regular","trial","conversionReward"],u.w)
B.b5={user:0,submission:1,official:2}
B.B=new A.C(B.b5,["\u7528\u6237\u89c4\u5219\u5305\uff08\u81ea\u5236\u3001\u6587\u4ef6\u3001\u5206\u4eab\u7801\uff09","\u6295\u7a3f\u5ba1\u6838\uff08\u7533\u8bf7\u8f6c\u4e3a\u5b98\u65b9\uff09","\u5b98\u65b9\u89c4\u5219\u5305\uff08\u540e\u53f0\u53d1\u5e03\u3001\u5b98\u65b9\u76ee\u5f55\uff09"],u.w)
B.bQ={money:0,hours:1,number:2,percent:3,bool:4,enum:5,text:6,date:7}
B.x=new A.C(B.bQ,["\u91d1\u989d","\u8bfe\u65f6","\u6570\u503c","\u767e\u5206\u6bd4","\u5e03\u5c14\u503c","\u9009\u9879","\u6587\u672c","\u65e5\u671f"],u.w)
B.c1={id:0,type:1,date:2,studentId:3,obligationId:4,units:5,key:6,value:7,quantity:8,from:9,to:10,rate:11,amount:12,"band.index":13,"band.from":14,"band.to":15}
B.S=new A.C(B.c1,["\u8be5\u9879\u7684 ID","\u8be5\u4e8b\u4ef6\u7684\u7c7b\u578b","\u8be5\u4e8b\u4ef6\u7684\u65e5\u671f","\u8be5\u4e8b\u4ef6\u7684\u5b66\u751f ID","\u8be5\u4e8b\u4ef6\u7684\u6743\u76ca ID","\u8be5\u4e8b\u4ef6\u7684\u6570\u91cf","\u8be5\u9879\u7684\u952e","\u8be5\u9879\u7684\u5408\u8ba1","\u8be5\u6bb5\u7684\u6570\u91cf","\u8be5\u6bb5\u7684\u8d77\u70b9","\u8be5\u6bb5\u7684\u7ec8\u70b9","\u8be5\u6bb5\u7684\u5355\u4ef7","\u8be5\u6bb5\u7684\u91d1\u989d","\u8be5\u6bb5\u6240\u5728\u533a\u95f4\u7684\u5e8f\u53f7\uff08\u4ece 0 \u8d77\uff09","\u8be5\u6bb5\u6240\u5728\u533a\u95f4\u7684\u8d77\u70b9","\u8be5\u6bb5\u6240\u5728\u533a\u95f4\u7684\u7ec8\u70b9"],u.w)
B.bo={deterministic:0,non_negative_base:1,no_runtime_faults:2,session_monotonic_duration:3,no_show_not_above_normal:4,same_instant_consistency:5,period_partition:6,period_monotonic_hours:7,replace_no_double_pay:8,obligation_conservation:9}
B.f=new A.C(B.bo,["\u7ed3\u679c\u786e\u5b9a\uff1a\u540c\u4e00\u8f93\u5165\u91cd\u590d\u8ba1\u7b97\u3001\u8bfe\u6b21\u6216\u4e8b\u4ef6\u6362\u987a\u5e8f\u3001\u6743\u76ca\u5206\u6279\u5904\u7406\uff0c\u7ed3\u679c\u90fd\u76f8\u540c","\u666e\u901a\uff08base\uff09\u660e\u7ec6\u5728\u5e38\u89c1\u8f93\u5165\u4e0b\u4e0d\u51fa\u73b0\u8d1f\u6570","\u5e38\u89c1\u8f93\u5165\u4e0b\u4e0d\u51fa\u73b0\u9664\u96f6\u3001\u6ea2\u51fa\u3001\u9012\u5f52\u6216\u8d85\u51fa\u6b65\u6570\u9884\u7b97","\u5355\u8282\u8bfe\uff1a\u5176\u4ed6\u6761\u4ef6\u76f8\u540c\u65f6\uff0c\u8bfe\u65f6\uff08\u6216\u5956\u52b1\u8bfe\u65f6\uff09\u8d8a\u957f\uff0c\u91d1\u989d\u4e0d\u4f1a\u53d8\u5c11","\u9e3d\u5b50\u8bfe\u91d1\u989d\u4e0d\u8d85\u8fc7\u540c\u4e00\u8282\u8bfe\u6b63\u5e38\u4e0a\u8bfe\u7684\u91d1\u989d","\u540c\u4e00\u65f6\u523b\u7684\u4e24\u8282\u8bfe\u4e0e\u76f8\u9694\u4e00\u5206\u949f\u7684\u4e24\u8282\u8bfe\uff0c\u6309\u76f8\u540c\u5148\u540e\u987a\u5e8f\u7d2f\u8ba1\u65f6\u91d1\u989d\u76f8\u540c","\u671f\u95f4\u9996\u5c3e\u76f8\u63a5\u3001\u4e0d\u91cd\u53e0\u4e0d\u9057\u6f0f\uff1b\u671f\u95f4\u7b2c\u4e00\u5929\u548c\u6700\u540e\u4e00\u5929\u8ba1\u5165\uff0c\u524d\u4e00\u5929\u548c\u7ed3\u675f\u65e5\u4e0d\u8ba1\u5165","\u671f\u95f4\u5408\u8ba1\uff08\u5355\u8282\u91d1\u989d \u2212 \u88ab\u66ff\u4ee3\u660e\u7ec6 + \u671f\u95f4\u660e\u7ec6\uff09\u4e0d\u4f1a\u56e0\u4e3a\u6b63\u5f0f\u8bfe\u8bfe\u65f6\u589e\u52a0\u800c\u53d8\u5c11","\u66ff\u4ee3\u6309\u8bfe\u8ba1\u85aa\u65f6\uff0c\u6ca1\u6709\u88ab\u66ff\u4ee3\u3001\u4ecd\u6309\u8bfe\u8ba1\u85aa\u7684\u8bfe\u4e0d\u4f1a\u518d\u8ba1\u5165 mode \u4e3a replace \u7684\u671f\u95f4\u660e\u7ec6\uff08\u4e0d\u91cd\u590d\u8ba1\u85aa\uff1bmode \u4e3a add \u7684\u660e\u7ec6\u662f\u53e6\u52a0\u7684\u94b1\uff0c\u4e0d\u53d7\u6b64\u9650\uff09","\u5ef6\u8fdf\u6743\u76ca\uff1a\u5df2\u5151\u73b0\u6570\u91cf + \u5269\u4f59\u6570\u91cf = \u6743\u76ca\u603b\u91cf\uff0c\u4e14\u4e0d\u51fa\u73b0\u8d1f\u6570"],u.w)
B.l={}
B.aY=new A.C(B.l,[],A.ai("C<c,bD>"))
B.T=new A.C(B.l,[],A.ai("C<c,k>"))
B.aX=new A.C(B.l,[],A.ai("C<c,cZ>"))
B.C=new A.C(B.l,[],u.w)
B.e=new A.C(B.l,[],u.z)
B.co={"period.lessons":0,"month.lessons":1,"period.groupLessons":2,"period.events":3}
B.b_=new A.C(B.co,["lessons","lessons","lessons","events"],u.w)
B.bj={"trial.kind":0,"trial.converted":1}
B.b0=new A.C(B.bj,[null,null],u.z)
B.Y={regular:0,trial:1,conversionReward:2,noShow:3}
B.i=new A.C(B.Y,["\u6b63\u5f0f\u8bfe\u5206\u652f","\u8bd5\u542c\u8bfe\u5206\u652f","\u8f6c\u5316\u5956\u52b1\u8bfe\u5206\u652f","\u9e3d\u5b50\u8bfe\u5206\u652f"],u.w)
B.U=new A.C(B.Y,["\u9002\u7528\u4e8e\u672a\u6807\u8bb0\u9e3d\u5b50\u8bfe\u7684\u6b63\u5f0f\u8bfe","\u9002\u7528\u4e8e\u672a\u6807\u8bb0\u9e3d\u5b50\u8bfe\u7684\u8bd5\u542c\u8bfe","\u9002\u7528\u4e8e\u672a\u6807\u8bb0\u9e3d\u5b50\u8bfe\u7684\u8f6c\u5316\u5956\u52b1\u8bfe","\u9002\u7528\u4e8e\u6807\u8bb0\u4e3a\u9e3d\u5b50\u8bfe\u7684\u4efb\u4f55\u8bfe\u578b"],u.w)
B.ct={"+":0,"-":1,"*":2,"/":3}
B.b1=new A.C(B.ct,[" + "," \u2212 "," \xd7 "," \xf7 "],u.w)
B.bb={official_catalog:0,admin:1,authored:2,file:3,share:4}
B.u=new A.C(B.bb,["\u670d\u52a1\u5668\u5b98\u65b9\u76ee\u5f55","\u540e\u53f0\u4e0a\u4f20\uff08\u7ba1\u7406\u5458\uff09","\u8f6f\u4ef6\u5185\u5236\u4f5c\u6216\u7c98\u8d34\uff08\u542b AI \u751f\u6210\uff09","\u5bfc\u5165 .ttmrule \u6587\u4ef6","\u5206\u4eab\u7801\u5bfc\u5165"],u.w)
B.V={session:0,sessions:1,period:2,month:3,obligations:4}
B.b2=new A.C(B.V,["\u5355\u8282\u8bfe","\u6279\u91cf\u8bfe\u6b21","\u671f\u95f4","\u6708\u5ea6","\u5ef6\u8fdf\u6743\u76ca"],u.w)
B.cH=new A.dJ("calendar_month","account_frozen",null,null,null,null)
B.aE=t([],u.d)
B.cR=new A.aL(B.aE)
B.cD={id:0,type:1,noShow:2,minutes:3,hours:4,date:5,startTime:6,timezone:7,utc:8,rewardHours:9,institutionId:10,groupId:11,studentId:12,gradeKey:13,pricingKey:14,price:15,trial:16,lines:17,fields:18,student:19,grade:20}
B.cS=new A.m(B.cD,21,u.M)
B.c5={key:0,label:1}
B.a1=new A.m(B.c5,2,u.M)
B.bc={key:0,quantity:1,from:2,to:3}
B.cT=new A.m(B.bc,4,u.M)
B.bO={id:0,type:1,date:2,studentId:3,obligationId:4,units:5}
B.E=new A.m(B.bO,6,u.M)
B.a2=new A.m(B.D,3,u.M)
B.cy={id:0,name:1,version:2,description:3,source:4,tests:5,fixtures:6,semanticParams:7,explain:8}
B.cU=new A.m(B.cy,9,u.M)
B.b9={"lesson.id":0,"lesson.type":1,"lesson.noShow":2,"lesson.minutes":3,"lesson.hours":4,"lesson.date":5,"lesson.weekday":6,"lesson.startTime":7,"lesson.timezone":8,"lesson.utc":9,"lesson.rewardHours":10,"lesson.institutionId":11,"grade.key":12,"grade.label":13,"student.id":14,"student.customHourlyRate":15,"trial.kind":16,"trial.converted":17}
B.a3=new A.m(B.b9,18,u.M)
B.cu={repeat:0,lesson:1}
B.cV=new A.m(B.cu,2,u.M)
B.bV={id:0,type:1,pricingKey:2,utc:3,date:4,revisionId:5,studentId:6,institutionId:7,lesson:8,student:9,grade:10,trial:11,sourceEventId:12,toInstitutionId:13}
B.cW=new A.m(B.bV,14,u.M)
B.bS={description:0}
B.cX=new A.m(B.bS,1,u.M)
B.cq={previous:0}
B.cY=new A.m(B.cq,1,u.M)
B.ce={lines:0,replaces:1}
B.cZ=new A.m(B.ce,2,u.M)
B.cE={key:0,date:1,timezone:2,lessons:3,students:4,grades:5,institution:6,fields:7,events:8}
B.d_=new A.m(B.cE,9,u.M)
B.ch={student:0,lesson:1,institution:2}
B.F=new A.m(B.ch,3,u.M)
B.v=new A.m(B.V,5,u.M)
B.cd={lines:0}
B.d0=new A.m(B.cd,1,u.M)
B.bi={id:0,on:1,when:2,value:3,unit:4,trigger:5,installments:6,maxPerEvent:7,redeemAs:8,pricingVersion:9,expiry:10,cancelWhen:11,description:12,onSourceDeleted:13,onStudentMoved:14,onRuleUpgrade:15,onExpired:16,onSettled:17,settlement:18}
B.d1=new A.m(B.bi,19,u.M)
B.cg={key:0,label:1,type:2,scale:3,min:4,max:5,options:6}
B.d2=new A.m(B.cg,7,u.M)
B.cl={normalAmount:0,regularAmount:1}
B.a4=new A.m(B.cl,2,u.M)
B.cr={type:0,timezone:1,closeDelayDays:2,weekStart:3,startDay:4,days:5}
B.d3=new A.m(B.cr,6,u.M)
B.cA={"obligation.id":0,"obligation.unit":1,"obligation.total":2,"obligation.remaining":3,"obligation.createdDate":4,"obligation.triggerCount":5,"obligation.redeemedCount":6}
B.d4=new A.m(B.cA,7,u.M)
B.b7={active:0,fulfilled:1,expired:2,cancelled:3}
B.d5=new A.m(B.b7,4,u.M)
B.G=new A.m(B.Z,4,u.M)
B.bz={"lesson.id":0,"lesson.type":1,"lesson.noShow":2,"lesson.minutes":3,"lesson.hours":4,"lesson.date":5,"lesson.weekday":6,"lesson.startTime":7,"lesson.timezone":8,"lesson.utc":9,"lesson.rewardHours":10,"lesson.institutionId":11,"grade.key":12,"grade.label":13,"student.id":14,"student.customHourlyRate":15,"trial.kind":16,"trial.converted":17,"student.priorRegularHours":18,"student.priorRegularHoursHere":19,"student.priorRegularHoursGroup":20,"institution.id":21}
B.a6=new A.m(B.bz,22,u.M)
B.cz={lessons:0,students:1,grades:2,institution:3}
B.d6=new A.m(B.cz,4,u.M)
B.be={authored:0,file:1,share:2}
B.a7=new A.m(B.be,3,u.M)
B.cF={"event.id":0,"event.type":1,"event.date":2}
B.d7=new A.m(B.cF,3,u.M)
B.bG={lesson:0,student:1,grade:2,trial:3,institution:4}
B.d8=new A.m(B.bG,5,u.M)
B.bK={add:0,replace:1}
B.d9=new A.m(B.bK,2,u.M)
B.cv={stage:0,input:1}
B.da=new A.m(B.cv,2,u.M)
B.bw={event:0,when:1,nth:2}
B.db=new A.m(B.bw,3,u.M)
B.b4={student:0,grade:1,institution:2}
B.dc=new A.m(B.b4,3,u.M)
B.bk={utc:0,clock:1,id:2}
B.dd=new A.m(B.bk,3,u.M)
B.c9={label:0}
B.de=new A.m(B.c9,1,u.M)
B.bq={E_OVERFLOW:0,E_STEP_BUDGET:1,E_DIV_ZERO:2,E_INTERNAL:3,E_RECURSION:4,E_TIER_NO_MATCH:5,E_ALLOCATE_UNCOVERED:6}
B.df=new A.m(B.bq,7,u.M)
B.bX={format:0,language:1,id:2,name:3,version:4,source:5,description:6,scope:7,parameters:8,customFields:9,definitions:10,periodDefinition:11,session:12,obligations:13,conversionReward:14,period:15,monthly:16,fixtures:17,tests:18,semanticParams:19,explain:20}
B.dg=new A.m(B.bX,21,u.M)
B.c6={kind:0,converted:1}
B.dh=new A.m(B.c6,2,u.M)
B.bd={all:0,institutions:1,groups:2}
B.dj=new A.m(B.bd,3,u.M)
B.bL={afterDays:0}
B.dk=new A.m(B.bL,1,u.M)
B.bB={op:0,package:1,params:2,input:3,options:4}
B.dl=new A.m(B.bB,5,u.M)
B.cs={session:0,sessions:1,period:2,periodFor:3,obligations:4,month:5}
B.dm=new A.m(B.cs,6,u.M)
B.cf={mode:0,replaces:1}
B.dn=new A.m(B.cf,2,u.M)
B.bI={period:0,timezone:1,lessons:2,students:3,grades:4,institution:5,fields:6,events:7,group:8}
B.dp=new A.m(B.bI,9,u.M)
B.bZ={id:0,fields:1}
B.dq=new A.m(B.bZ,2,u.M)
B.bW={grades:0}
B.dr=new A.m(B.bW,1,u.M)
B.a8=new A.m(B.W,3,u.M)
B.b8={channel:0,existing:1,random:2}
B.dt=new A.m(B.b8,3,u.M)
B.bM={events:0,obligations:1,asOf:2}
B.du=new A.m(B.bM,3,u.M)
B.cn={official_catalog:0,admin:1}
B.y=new A.m(B.cn,2,u.M)
B.c8={money:0,hours:1,number:2,percent:3}
B.H=new A.m(B.c8,4,u.M)
B.bm={"student.priorRegularHours":0,"student.priorRegularHoursHere":1,"student.priorRegularHoursGroup":2}
B.I=new A.m(B.bm,3,u.M)
B.cC={when:0,sessionLineIds:1}
B.dv=new A.m(B.cC,2,u.M)
B.j=new A.m(B.l,0,u.M)
B.dw=new A.m(B.l,0,A.ai("m<z>"))
B.a9=new A.m(B.l,0,A.ai("m<q>"))
B.bl={trial_converted:0,lesson_completed:1}
B.aa=new A.m(B.bl,2,u.M)
B.c0={period:0,timezone:1,lessons:2,groupLessons:3,events:4,students:5,grades:6,institution:7,group:8,fields:9}
B.dy=new A.m(B.c0,10,u.M)
B.cp={per_lesson:0,with_period:1}
B.dz=new A.m(B.cp,2,u.M)
B.dA=new A.m(B.a_,2,u.M)
B.c7={institution:0,gradeRates:1,students:2,studentGradeKeys:3}
B.dB=new A.m(B.c7,4,u.M)
B.bH={money:0,hours:1,number:2,percent:3,bool:4,enum:5,text:6}
B.ab=new A.m(B.bH,7,u.M)
B.cm={official:0,user:1}
B.dC=new A.m(B.cm,2,u.M)
B.bf={key:0,label:1,type:2,columns:3,fields:4,default:5,scale:6,min:7,max:8,options:9,description:10}
B.dD=new A.m(B.bf,11,u.M)
B.bn={text:0,when:1,forEach:2,empty:3}
B.dF=new A.m(B.bn,4,u.M)
B.cj={key:0,owner:1,type:2,label:3,schemaVersion:4,options:5,scale:6,min:7,max:8,aliases:9,description:10}
B.dG=new A.m(B.cj,11,u.M)
B.c_={institution:0,period:1}
B.dH=new A.m(B.c_,2,u.M)
B.dI=new A.cf(["__proto__","constructor","prototype"],A.ai("cf<c>"))
B.ck={key:0,date:1,timezone:2}
B.dJ=new A.m(B.ck,3,u.M)
B.cw={stepBudget:0}
B.dK=new A.m(B.cw,1,u.M)
B.bN={money:0,hours:1,number:2,percent:3,bool:4,enum:5}
B.dL=new A.m(B.bN,6,u.M)
B.bD={id:0,version:1,contentHash:2}
B.dM=new A.m(B.bD,3,u.M)
B.cB={calendar_week:0,calendar_month:1,calendar_quarter:2,fixed_cycle:3,rolling_days:4}
B.ac=new A.m(B.cB,5,u.M)
B.cc={line:0}
B.dN=new A.m(B.cc,1,u.M)
B.cG={trial_converted:0,lesson_completed:1,source_deleted:2,student_moved:3,rule_upgrade:4}
B.ad=new A.m(B.cG,5,u.M)
B.bt={id:0,customHourlyRate:1,gradeKey:2,fields:3,base:4,priorRegularHours:5,priorRegularHoursHere:6,priorRegularHoursGroup:7}
B.dO=new A.m(B.bt,8,u.M)
B.bF={mode:0,channel:1,signatureVerified:2,params:3,previous:4,trial:5}
B.dP=new A.m(B.bF,6,u.M)
B.bT={id:0,gradeKey:1,customHourlyRate:2}
B.dQ=new A.m(B.bT,3,u.M)
B.bh={id:0,templateId:1,sourceEventId:2,studentId:3,institutionId:4,revisionId:5,created:6,createdDate:7,unit:8,total:9,remaining:10,installments:11,redeemedCount:12,triggerCount:13,status:14,expiresOn:15,pricingVersion:16,redeemAs:17,policies:18,pricingContext:19,redemptions:20}
B.dR=new A.m(B.bh,21,u.M)
B.bE={var:0,param:1,field:2,ref:3,"+":4,"-":5,"*":6,"/":7,min:8,max:9,round_money:10,"==":11,"!=":12,">":13,">=":14,"<":15,"<=":16,and:17,or:18,not:19,is_empty:20,if:21,case:22,lookup:23,tier_pick:24,tiered:25,segmented:26,sum:27,count:28,group_sum:29,allocate:30}
B.dS=new A.m(B.bE,31,u.M)
B.ca={label:0,description:1}
B.ae=new A.m(B.ca,2,u.M)
B.af=new A.m(B.X,4,u.M)
B.c4={key:0,date:1}
B.dT=new A.m(B.c4,2,u.M)
B.bR={"period.key":0,"period.start":1,"period.end":2,"period.type":3,"period.timezone":4,"period.lessons":5,"period.groupLessons":6,"period.events":7,"month.key":8,"month.lessons":9,"institution.id":10,"group.id":11}
B.dU=new A.m(B.bR,12,u.M)
B.ba={timing:0,pricingVersion:1,hours:2,when:3,expiry:4,maxPerEvent:5,onSourceDeleted:6,onStudentMoved:7,onRuleUpgrade:8,onExpired:9,onSettled:10,settlement:11}
B.dV=new A.m(B.ba,12,u.M)
B.br={engineInfo:0,check:1,session:2,sessions:3,period:4,periodFor:5,obligations:6,runTests:7,gate:8,canonical:9,translate:10,identity:11,versionCheck:12,trial:13,semanticSuite:14,legacyConvert:15,explain:16}
B.ag=new A.m(B.br,17,u.M)
B.cb={lesson_completed:0}
B.ah=new A.m(B.cb,1,u.M)
B.dX=A.dk("nb")
B.dY=A.dk("nc")
B.dZ=A.dk("ao")
B.e_=A.dk("t")
B.e0=A.dk("hZ")
B.e1=A.dk("i_")
B.bJ={"lesson.id":0,"lesson.type":1,"lesson.noShow":2,"lesson.minutes":3,"lesson.hours":4,"lesson.date":5,"lesson.weekday":6,"lesson.startTime":7,"lesson.timezone":8,"lesson.utc":9,"lesson.rewardHours":10,"lesson.institutionId":11,"grade.key":12,"grade.label":13,"student.id":14,"student.customHourlyRate":15,"trial.kind":16,"trial.converted":17,"institution.id":18,"event.id":19,"event.type":20,"event.date":21,"obligation.id":22,"obligation.unit":23,"obligation.total":24,"obligation.remaining":25,"obligation.createdDate":26,"obligation.triggerCount":27,"obligation.redeemedCount":28}
B.dx=new A.m(B.bJ,29,u.M)
B.ai=new A.bU("\u5ef6\u8fdf\u6743\u76ca\u89e6\u53d1",B.dx,B.F,!1)
B.e2=new A.bU("\u89c4\u5219\u8bf4\u660e\uff08explain\uff09\u7684\u6761\u4ef6",B.j,B.j,!1)
B.by={"lesson.id":0,"lesson.type":1,"lesson.noShow":2,"lesson.minutes":3,"lesson.hours":4,"lesson.date":5,"lesson.weekday":6,"lesson.startTime":7,"lesson.timezone":8,"lesson.utc":9,"lesson.rewardHours":10,"lesson.institutionId":11,"grade.key":12,"grade.label":13,"student.id":14,"student.customHourlyRate":15,"trial.kind":16,"trial.converted":17,"institution.id":18,"event.id":19,"event.type":20,"event.date":21}
B.dE=new A.m(B.by,22,u.M)
B.aj=new A.bU("\u5ef6\u8fdf\u6743\u76ca\u521b\u5efa",B.dE,B.F,!1)})();(function staticFields(){$.fq=null
$.ay=A.e([],u.H)
$.iU=null
$.iG=null
$.iF=null
$.jL=null
$.jF=null
$.jQ=null
$.hd=null
$.hp=null
$.ij=null
$.fr=A.e([],A.ai("y<Q<t>?>"))
$.j5=null
$.j6=null
$.j7=null
$.j8=null
$.i1=A.fi("_lastQuoRemDigits")
$.i2=A.fi("_lastQuoRemUsed")
$.d7=A.fi("_lastRemUsed")
$.i3=A.fi("_lastRem_nsh")})();(function lazyInitializers(){var t=hunkHelpers.lazyFinal,s=hunkHelpers.lazy
t($,"ne","k_",()=>A.hj("_$dart_dartClosure"))
t($,"nd","ir",()=>A.hj("_$dart_dartClosure_dartJSInterop"))
t($,"nK","kk",()=>A.e([new J.dA()],A.ai("y<cY>")))
t($,"nm","k3",()=>A.bd(A.fb({
toString:function(){return"$receiver$"}})))
t($,"nn","k4",()=>A.bd(A.fb({$method$:null,
toString:function(){return"$receiver$"}})))
t($,"no","k5",()=>A.bd(A.fb(null)))
t($,"np","k6",()=>A.bd(function(){var $argumentsExpr$="$arguments$"
try{null.$method$($argumentsExpr$)}catch(r){return r.message}}()))
t($,"ns","k9",()=>A.bd(A.fb(void 0)))
t($,"nt","ka",()=>A.bd(function(){var $argumentsExpr$="$arguments$"
try{(void 0).$method$($argumentsExpr$)}catch(r){return r.message}}()))
t($,"nr","k8",()=>A.bd(A.j2(null)))
t($,"nq","k7",()=>A.bd(function(){try{null.$method$}catch(r){return r.message}}()))
t($,"nv","kc",()=>A.bd(A.j2(void 0)))
t($,"nu","kb",()=>A.bd(function(){try{(void 0).$method$}catch(r){return r.message}}()))
t($,"nF","kh",()=>A.l5(0))
t($,"nD","Z",()=>A.d6(0))
t($,"nB","a9",()=>A.d6(1))
t($,"nC","hC",()=>A.d6(2))
t($,"nz","iu",()=>$.a9().J(0))
t($,"nx","it",()=>A.d6(1e4))
s($,"nA","kf",()=>A.a4("^\\s*([+-]?)((0x[a-f0-9]+)|(\\d+)|([a-z0-9]+))\\s*$",!1))
t($,"ny","ke",()=>A.l6(8))
t($,"nG","hD",()=>A.im(B.e_))
t($,"nP","kn",()=>{var r=A.eD(B.a6,u.N)
r.u(0,B.d7)
r.u(0,B.d4)
r.u(0,B.dU)
r.u(0,B.a4)
return r})
t($,"nf","k0",()=>A.a4("^(\\d{4})-(\\d{2})-(\\d{2})$",!0))
t($,"nw","kd",()=>A.a4("^(\\d{4}-\\d{2}-\\d{2})T(\\d{2}):(\\d{2}):(\\d{2})(?:\\.(\\d{1,9}))?Z$",!0))
t($,"nV","kp",()=>A.a4("^([01]\\d|2[0-3]):[0-5]\\d$",!0))
t($,"nR","hE",()=>A.a4("^(UTC|[A-Za-z]+(?:/[A-Za-z0-9_+\\-]+){1,2})$",!0))
t($,"nI","iv",()=>A.a4("\\{([A-Za-z][A-Za-z0-9_]*)\\}",!0))
t($,"nE","kg",()=>A.a4("^\\d{4}-\\d{2}-\\d{2}$",!0))
t($,"nO","km",()=>A.a4("^\\d{2}:\\d{2}$",!0))
t($,"nL","iw",()=>A.cm(60,1))
t($,"o0","kt",()=>A.a4("^user\\.[0-9a-f]{32}$",!0))
t($,"nJ","kj",()=>A.a4("^[0-9a-f]{32}$",!0))
t($,"nW","kq",()=>A.r(A.n(10).au(15),null))
t($,"nS","ec",()=>A.a4("^[A-Za-z][A-Za-z0-9_]{0,63}$",!0))
t($,"nT","iy",()=>A.j(["junior_high",A.cm(80,1),"senior_1",A.cm(90,1),"senior_2",A.cm(95,1),"senior_3",A.cm(100,1)],u.N,u.G))
t($,"nN","ix",()=>A.cm(3,1))
t($,"nM","kl",()=>A.cm(60,1))
t($,"nH","ki",()=>A.a4("^([+-]?)(\\d*)(?:\\.(\\d*))?(?:[eE]([+-]?\\d{1,4}))?$",!0))
t($,"nY","dl",()=>A.r(A.n(10).au(15),null))
t($,"nX","kr",()=>A.r(A.n(10).au(13),null))
t($,"nU","ko",()=>A.a4("^[A-Za-z][A-Za-z0-9_.\\-]{0,63}$",!0))
t($,"nZ","ks",()=>A.a4("^(?=.{1,128}$)[A-Za-z0-9][A-Za-z0-9_\\-]*(\\.[A-Za-z0-9][A-Za-z0-9_\\-]*)*$",!0))
t($,"o_","iz",()=>A.a4("^(0|[1-9]\\d{0,8})\\.(0|[1-9]\\d{0,8})\\.(0|[1-9]\\d{0,8})$",!0))
t($,"nk","G",()=>A.hU($.Z(),$.a9()))
t($,"nj","is",()=>{var r=$.a9()
return A.hU(r,r)})
t($,"ni","k2",()=>A.hU(A.n(100),$.a9()))
t($,"nh","k1",()=>A.a4("^-?(0|[1-9][0-9]*)(\\.[0-9]+)?$",!0))})();(function nativeSupport(){!function(){var t=function(a){var n={}
n[a]=1
return Object.keys(hunkHelpers.convertToFastObject(n))[0]}
v.getIsolateTag=function(a){return t("___dart_"+a+v.isolateTag)}
var s="___dart_isolate_tags_"
var r=Object[s]||(Object[s]=Object.create(null))
var q="_ZxYxX"
for(var p=0;;p++){var o=t(q+"_"+p+"_")
if(!(o in r)){r[o]=1
v.isolateTag=o
break}}v.dispatchPropertyName=v.getIsolateTag("dispatch_record")}()
hunkHelpers.setOrUpdateInterceptorsByTag({ArrayBuffer:A.bM,SharedArrayBuffer:A.bM,ArrayBufferView:A.cQ,DataView:A.dF,Uint16Array:A.dG,Uint8Array:A.cR})
hunkHelpers.setOrUpdateLeafTags({ArrayBuffer:true,SharedArrayBuffer:true,ArrayBufferView:false,DataView:true,Uint16Array:true,Uint8Array:false})
A.cl.$nativeSuperclassTag="ArrayBufferView"
A.d9.$nativeSuperclassTag="ArrayBufferView"
A.da.$nativeSuperclassTag="ArrayBufferView"
A.cP.$nativeSuperclassTag="ArrayBufferView"})()
Function.prototype.$1=function(a){return this(a)}
Function.prototype.$2=function(a,b){return this(a,b)}
Function.prototype.$0=function(){return this()}
Function.prototype.$3=function(a,b,c){return this(a,b,c)}
Function.prototype.$4=function(a,b,c,d){return this(a,b,c,d)}
Function.prototype.$1$2=function(a,b){return this(a,b)}
Function.prototype.$5=function(a,b,c,d,e){return this(a,b,c,d,e)}
Function.prototype.$1$0=function(){return this()}
convertAllToFastObject(w)
convertToFastObject($);(function(a){if(typeof document==="undefined"){a(null)
return}if(typeof document.currentScript!="undefined"){a(document.currentScript)
return}var t=document.scripts
function onLoad(b){for(var r=0;r<t.length;++r){t[r].removeEventListener("load",onLoad,false)}a(b.target)}for(var s=0;s<t.length;++s){t[s].addEventListener("load",onLoad,false)}})(function(a){v.currentScript=a
var t=A.n_
if(typeof dartMainRunner==="function"){dartMainRunner(t,[])}else{t([])}})})()