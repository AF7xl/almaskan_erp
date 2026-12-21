import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:almaskan_erp/erp_environment.dart';

const staging='abcdefghijklmnopqrst';
const production='zyxwvutsrqponmlkjihg';
const key='sb_publishable_syntheticfixture123456789';
ErpEnvironmentConfig config({String target='',bool test=false,bool demo=false,bool reuse=false,
  String url='',String publicKey='',String ref='',String other=''}) =>
  ErpEnvironmentConfig.resolve(target:target,legacyTest:test,legacyDemo:demo,
    url:url,key:publicKey,projectRef:ref,otherHostedRef:other,existingStagingApproved:reuse);

String jwt(String role)=>'e30.${base64Url.encode(utf8.encode(jsonEncode({'role':role}))).replaceAll('=','')}.fixture';
void main(){
  test('existing internal and offline demo retained without overrides',(){
    expect(config().environment,ErpEnvironment.internal);
    expect(config(demo:true).url,isEmpty);
    expect(()=>config(demo:true,url:ErpEnvironmentConfig.internalUrl),throwsFormatException);
  });
  test('local test only accepts loopback and public key',(){
    expect(config(test:true,url:'http://127.0.0.1:54321',publicKey:jwt('anon')).environment,ErpEnvironment.local);
    expect(()=>config(test:true,url:'http://127.0.0.1:54321',publicKey:jwt('service_role')),throwsFormatException);
    expect(()=>config(test:true,url:ErpEnvironmentConfig.internalUrl,publicKey:key),throwsFormatException);
  });
  test('staging and production require distinct new hosted references',(){
    expect(config(target:'staging',url:'https://$staging.supabase.co',publicKey:key,ref:staging,other:production).environment,ErpEnvironment.staging);
    expect(config(target:'production',url:'https://$production.supabase.co',publicKey:key,ref:production,other:staging).environment,ErpEnvironment.production);
    for(final ref in [staging,ErpEnvironmentConfig.internalRef,ErpEnvironmentConfig.websiteRef]){
      expect(()=>config(target:'staging',url:'https://$ref.supabase.co',publicKey:key,ref:ref,other:staging),throwsFormatException);
    }
    expect(()=>config(target:'production',url:'https://$staging.supabase.co',publicKey:key,ref:production,other:staging),throwsFormatException);
    expect(()=>config(target:'staging',url:'https://$staging.supabase.co',publicKey:'sb_secret_fake',ref:staging,other:production),throwsFormatException);
    expect(()=>config(target:'production'),throwsFormatException);
    expect(()=>config(target:'production',test:true),throwsFormatException);
  });
  test('explicit use of existing ERP is staging-only; production remains distinct',(){
    const existing=ErpEnvironmentConfig.internalRef;
    const url=ErpEnvironmentConfig.internalUrl;
    expect(config(target:'staging',url:url,publicKey:key,ref:existing,reuse:true).environment,ErpEnvironment.staging);
    expect(config(target:'staging',url:url,publicKey:key,ref:existing,reuse:true,other:production).environment,ErpEnvironment.staging);
    expect(()=>config(target:'staging',url:url,publicKey:key,ref:existing),throwsFormatException);
    expect(()=>config(target:'staging',url:url,publicKey:key,ref:existing,reuse:true,other:existing),throwsFormatException);
    expect(()=>config(target:'production',url:url,publicKey:key,ref:existing,other:production,reuse:true),throwsFormatException);
    expect(()=>config(target:'production',url:url,publicKey:key,ref:existing,other:production),throwsFormatException);
    expect(config(target:'production',url:'https://$production.supabase.co',publicKey:key,ref:production,other:existing).environment,ErpEnvironment.production);
    expect(()=>config(target:'staging',url:'https://$staging.supabase.co',publicKey:key,ref:staging,reuse:true),throwsFormatException);
    expect(()=>config(demo:true,reuse:true),throwsFormatException);
  });
}

