import 'dart:convert';

/// Build-time environment selection. Never accept a service-role/secret key.
/// Existing internal ERP is retained for compatibility, not commercial hosting.
enum ErpEnvironment { internal, local, staging, production, demo }

class ErpEnvironmentConfig {
  const ErpEnvironmentConfig._(this.environment,this.url,this.publicKey);
  final ErpEnvironment environment;
  final String url,publicKey;
  static const internalRef='njzotqunubczpvhzmysb';
  static const websiteRef='idznjpgcwxkzabgxqfhy';
  static const internalUrl='https://$internalRef.supabase.co';
  static const internalKey='sb_publishable_PuX0EuK7AVbq--UVlnLi6w_8XbceJnA';

  static ErpEnvironmentConfig resolve({
    required String target, required bool legacyTest, required bool legacyDemo,
    required String url, required String key, required String projectRef,
    required String otherHostedRef,
  }) {
    final name=target.isEmpty?(legacyDemo?'demo':legacyTest?'local':'internal'):target;
    if ((legacyTest&&legacyDemo)||(legacyTest&&name!='local')||
        (legacyDemo&&name!='demo')) {
      throw const FormatException('Conflicting ERP environment flags');
    }
    final environment=ErpEnvironment.values.where((e)=>e.name==name).firstOrNull;
    if(environment==null)throw const FormatException('Unknown ERP environment');
    if(environment==ErpEnvironment.demo || environment==ErpEnvironment.internal) {
      if(url.isNotEmpty||key.isNotEmpty||projectRef.isNotEmpty||otherHostedRef.isNotEmpty){
        throw const FormatException('Unexpected environment override');
      }
      return environment==ErpEnvironment.demo
        ? const ErpEnvironmentConfig._(ErpEnvironment.demo,'','')
        : const ErpEnvironmentConfig._(ErpEnvironment.internal,internalUrl,internalKey);
    }
    final uri=Uri.tryParse(url);
    if(uri==null||uri.userInfo.isNotEmpty||uri.hasQuery||uri.hasFragment||
        (uri.path.isNotEmpty&&uri.path!='/')){
      throw const FormatException('Invalid ERP backend address');
    }
    if(environment==ErpEnvironment.local){
      // Legacy local anon JWTs are accepted only after verifying role.
      if(uri.scheme!='http'||!{'localhost','127.0.0.1'}.contains(uri.host)||
          uri.port!=54321||projectRef.isNotEmpty||otherHostedRef.isNotEmpty||
          !isClientKey(key,allowLegacy:true)){
        throw const FormatException('Invalid local backend configuration');
      }
    } else {
      final refPattern=RegExp(r'^[a-z0-9]{20}$');
      if (!refPattern.hasMatch(projectRef)||!refPattern.hasMatch(otherHostedRef)||
          projectRef==otherHostedRef||
          {internalRef,websiteRef}.contains(projectRef)||
          {internalRef,websiteRef}.contains(otherHostedRef)||
          uri.scheme!='https'||uri.hasPort||uri.host!='$projectRef.supabase.co'||
          !isClientKey(key)){
        throw const FormatException('Hosted targets must be distinct approved projects');
      }
    }
    return ErpEnvironmentConfig._(environment,url,key);
  }
}

bool isClientKey(String key,{bool allowLegacy=false}){
  if(RegExp(r'^sb_publishable_[A-Za-z0-9_-]{20,}$').hasMatch(key))return true;
  if(!allowLegacy||key.length>4096)return false;
  try{
    final parts=key.split('.');
    if(parts.length!=3)return false;
    final payload=jsonDecode(utf8.decode(base64Url.decode(base64Url.normalize(parts[1]))));
    // This is a build guard, not token authentication. Supabase validates JWTs.
    return payload is Map&&payload['role']=='anon';
  }catch(_){return false;}
}
