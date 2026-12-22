import 'package:flutter_test/flutter_test.dart';
import 'package:almaskan_erp/marketing_handoff.dart';

void main(){
  test('Private approved staging trial opens signup, default remains closed',(){
    expect(marketingDestination(audience:WebsiteAudience.staging,trial:true),isNull);
    final target=marketingDestination(audience:WebsiteAudience.staging,trial:true,privateSignupApproved:true);
    expect(target.toString(),'https://infitbooks-staging.pages.dev/?intent=trial');
    expect(wantsTrialEntry(target!,registrationEnabled:true,operatorConsole:false),isTrue);
    expect(wantsTrialEntry(target,registrationEnabled:true,operatorConsole:true),isFalse);
  });
  test('Trial and login go to different ERP entry intent',(){
    final trial=marketingDestination(audience:WebsiteAudience.local,trial:true)!;
    final login=marketingDestination(audience:WebsiteAudience.local,trial:false)!;
    expect(trial.toString(),'http://127.0.0.1:3003/?intent=trial');
    expect(login.queryParameters['intent'],'login');
    expect(wantsTrialEntry(trial,registrationEnabled:true,operatorConsole:false),isTrue);
    expect(wantsTrialEntry(login,registrationEnabled:true,operatorConsole:false),isFalse);
    expect(wantsTrialEntry(trial,registrationEnabled:false,operatorConsole:false),isFalse);
    expect(wantsTrialEntry(trial,registrationEnabled:true,operatorConsole:true),isFalse);
    expect(wantsTrialEntry(Uri.parse('https://example.com/?intent=trial&intent=login'),registrationEnabled:true,operatorConsole:false),isFalse);
  });
  test('Closed and private staging cannot offer public signup',(){
    expect(marketingDestination(audience:WebsiteAudience.closed,trial:true),isNull);
    expect(marketingDestination(audience:WebsiteAudience.staging,trial:true),isNull);
    expect(marketingDestination(audience:WebsiteAudience.staging,trial:false)!.host,'infitbooks-staging.pages.dev');
  });
  test('Commercial origin must be an explicit clean HTTPS customer domain',(){
    for(final origin in ['','http://app.example.com','https://admin.example.com',
      'https://staging.example.com','https://infitbooks-staging.pages.dev',
      'https://example.supabase.co','https://app.example.com/?redirect=https://other.example',
      'https://app.example.com/login','https://someone@app.example.com','https://app.example.com:8443']){
      expect(marketingDestination(audience:WebsiteAudience.commercial,trial:true,approvedOrigin:origin),isNull,reason:origin);
    }
    final url=marketingDestination(audience:WebsiteAudience.commercial,trial:true,approvedOrigin:'https://app.example.com');
    expect(url.toString(),'https://app.example.com/?intent=trial');
  });
}
