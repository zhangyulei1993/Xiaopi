import assert from 'node:assert/strict'
import {readFileSync} from 'node:fs'
import vm from 'node:vm'
import test from 'node:test'
import ts from 'typescript'
const source=readFileSync(new URL('../../../admin/src/config/configChanges.ts',import.meta.url),'utf8')
const code=ts.transpileModule(source,{compilerOptions:{module:ts.ModuleKind.CommonJS,target:ts.ScriptTarget.ES2022}}).outputText
const exports={}
vm.runInNewContext(code,{exports,require:name=>{if(name==='./navigation')return {pagePresentationOptions:[{key:'home',label:'首页'}]};throw new Error(name)}})
const {configChanges,restoreChange}=exports

test('first copy overrides are reviewed and cancelled individually',()=>{
 const before={pagePresentations:{home:{title:'首页'}}}
 const after={pagePresentations:{home:{title:'首页',copy:{搜索:'找小区',清除筛选:'清空'}}}}
 const rows=configChanges(before,after)
 assert.equal(rows.length,2)
 assert.deepEqual(Array.from(rows,r=>r.label).sort(),['搜索','清除筛选'].sort())
 restoreChange(after,before,rows.find(r=>r.label==='搜索'))
 assert.equal(after.pagePresentations.home.copy.搜索,undefined)
 assert.equal(after.pagePresentations.home.copy.清除筛选,'清空')
 assert.equal(configChanges(before,after).length,1)
})
test('removing an override is a named individual change; empty copy maps are not changes',()=>{
 const before={pagePresentations:{home:{copy:{搜索:'旧搜索'}}}}
 const after={pagePresentations:{home:{}}}
 const rows=configChanges(before,after)
 assert.equal(rows.length,1)
 assert.equal(rows[0].label,'搜索')
 assert.equal(configChanges({pagePresentations:{home:{}}},{pagePresentations:{home:{copy:{}}}}).length,0)
})
