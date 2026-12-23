// Integration test on a separate schema. Run in apps/api after npm run build.
const { NestFactory } = require('@nestjs/core');
const { randomUUID } = require('node:crypto');
const { resolve } = require('node:path');
const { spawn } = require('node:child_process');
const { Pool } = require('pg');
const schema='yoyo_test_'+randomUUID().replaceAll('-','');
const root=resolve(__dirname,'../../..');
process.env.NODE_ENV='test';
process.env.YOYO_TEST_SCHEMA=schema;
process.loadEnvFile(resolve(root,'.env.rtc'));
const { AppModule }=require('../dist/app.module.js');
const pool=new Pool({host:'127.0.0.1',port:Number(process.env.POSTGRES_PORT??15432),
 database:process.env.POSTGRES_DB??'yoyo',user:process.env.POSTGRES_USER??'yoyo',password:process.env.POSTGRES_PASSWORD??'yoyo_dev_password'});
async function check(){
 let app;
 await pool.query('create schema '+schema);
 try{
 app=await NestFactory.create(AppModule,{logger:['error'],abortOnError:false});
 app.setGlobalPrefix('api/v1');
 await app.listen(13001,'127.0.0.1');
 const runner=spawn('docker',['run','--rm','--network','social_app_default','-v',resolve(root,'build/retry/linux')+':/libs:ro','-v',resolve(root,'scripts')+':/tests:ro','-e','TEST_DOCKER=1','-e','TEST_API_PORT=13001','-e','PYTHONPATH=/libs','python:3.12-slim','python','/tests/rtc-smoke.py'],{stdio:'inherit',windowsHide:true});
 await new Promise((ok,fail)=>{runner.on('error',fail);runner.on('exit',code=>code===0?ok():fail(new Error('RTC runner failed '+code)));});
 }finally{
 if(app)await app.close();
 await pool.query('drop schema if exists '+schema+' cascade');
 }
}
check().catch(e=>{console.error(e);process.exitCode=1;}).finally(()=>pool.end());
