/// Explicit website-to-ERP navigation. No passwords, tokens, prices or access
/// grants cross this boundary. The ERP alone decides whether registration is open.
enum WebsiteAudience { closed, local, staging, commercial }

Uri? marketingDestination({required WebsiteAudience audience,required bool trial,
    String approvedOrigin='',bool privateSignupApproved=false}) {
  switch(audience) {
    case WebsiteAudience.closed:
      return null;
    case WebsiteAudience.local:
      return Uri.http('127.0.0.1:3003','/',{'intent':trial?'trial':'login'});
    case WebsiteAudience.staging:
      // The existing staging project is private and does not accept public signup.
      return trial&&!privateSignupApproved?null:Uri.https('infitbooks-staging.pages.dev','/',{'intent':trial?'trial':'login'});
    case WebsiteAudience.commercial:
      final uri=Uri.tryParse(approvedOrigin);
      if(uri==null||uri.scheme!='https'||uri.hasPort||uri.userInfo.isNotEmpty||
          uri.hasQuery||uri.hasFragment||(uri.path.isNotEmpty&&uri.path!='/')||
          !RegExp(r'^(?:[a-z0-9](?:[a-z0-9-]*[a-z0-9])?\.)+[a-z]{2,}$').hasMatch(uri.host)||
          uri.host.split('.').any((part)=>part=='admin'||part=='staging'||part=='test')||
          uri.host.endsWith('.pages.dev')||uri.host.endsWith('.supabase.co')||
          uri.host.endsWith('.cloudflareaccess.com')||uri.host.endsWith('.workers.dev')) {
        return null;
      }
      return uri.replace(path:'/',queryParameters:{'intent':trial?'trial':'login'});
  }
}

/// Only an explicit trial intent is recognized, and only when ERP registration
/// is enabled for customers. It never overrides auth or registration eligibility.
bool wantsTrialEntry(Uri uri,{required bool registrationEnabled,required bool operatorConsole}) =>
    registrationEnabled&&!operatorConsole&&
      uri.queryParametersAll['intent']?.length==1&&uri.queryParameters['intent']=='trial';

/// Navigation preference only, never an entitlement or authorization.
bool wantsSubscriptionEntry(Uri uri,{required bool registrationEnabled,required bool operatorConsole}) =>
    wantsTrialEntry(uri,registrationEnabled:registrationEnabled,operatorConsole:operatorConsole)&&
    uri.queryParametersAll['preference']?.length==1&&uri.queryParameters['preference']=='subscribe'&&
    uri.queryParametersAll['plan']?.length==1&&{'standard','complete'}.contains(uri.queryParameters['plan']);
