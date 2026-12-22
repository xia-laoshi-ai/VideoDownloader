import {spawn} from 'node:child_process'
import {existsSync, mkdtempSync, rmSync} from 'node:fs'
import {join} from 'node:path'
import {tmpdir} from 'node:os'
import {once} from 'node:events'
import {setTimeout as wait} from 'node:timers/promises'

function videos(sources) {
    const found = new Map()
    for (const source of sources) {
        if (!URL.canParse(source)) continue
        const url = new URL(source)
        if (url.protocol !== 'https:' || url.username || url.password || url.port) continue
        const vimeo = url.pathname.match(/^\/video\/(\d+)\/?$/)
        const youtube = url.pathname.match(/^\/embed\/([\w-]{11})\/?$/)
        if (url.hostname === 'player.vimeo.com' && vimeo) {
            const hash = url.searchParams.get('h')
            found.set('v'+vimeo[1], url.origin+url.pathname+(hash ? '?h='+encodeURIComponent(hash) : ''))
        } else if (/^(www\.)?youtube(-nocookie)?\.com$/.test(url.hostname) && youtube) {
            found.set('y'+youtube[1], 'https://www.youtube.com/watch?v='+youtube[1])
        } else if (/(^|\.)behance\.net$/.test(url.hostname) && /\.(mp4|m3u8)$/i.test(url.pathname)) {
            found.set(url.pathname, url.href)
        }
    }
    return [...found.values()]
}

async function readProject(page) {
    const browser = [process.env.ProgramFiles, process.env['ProgramFiles(x86)'], process.env.LOCALAPPDATA]
        .filter(Boolean).flatMap(dir => [join(dir,'Google/Chrome/Application/chrome.exe'),
            join(dir,'Microsoft/Edge/Application/msedge.exe')]).find(existsSync)
    if (!browser) throw Error('需要 Chrome 或 Edge 才能打开 Behance 作品')
    const profile = mkdtempSync(join(tmpdir(),'behance-'))
    const child = spawn(browser, ['--no-first-run','--no-default-browser-check','--disable-extensions',
        '--remote-debugging-pipe','--user-data-dir='+profile,'about:blank'],
        {stdio:['ignore','ignore','ignore','pipe','pipe']})
    const closed = once(child,'close')
    let buffer = '', id = 0, sessionId
    const pending = new Map()
    child.stdio[4].setEncoding('utf8').on('data', chunk => {
        const parts = (buffer+chunk).split('\0')
        buffer = parts.pop()
        for (const part of parts) {
            const message = JSON.parse(part)
            pending.get(message.id)?.(message)
        }
    })
    function call(method, params={}) {
        return new Promise((resolve,reject) => {
            const key = ++id
            const timeout = setTimeout(()=>reject(Error('浏览器响应超时')),15000)
            pending.set(key, message => {
                clearTimeout(timeout)
                pending.delete(key)
                if (message.error) reject(Error('无法读取作品页面'))
                else resolve(message.result)
            })
            child.stdio[3].write(JSON.stringify({id:key,method,params,sessionId})+'\0')
        })
    }
    try {
        const {targetInfos} = await call('Target.getTargets')
        const tab = targetInfos.find(t => t.type==='page') ?? await call('Target.createTarget',{url:'about:blank'})
        sessionId = (await call('Target.attachToTarget',{targetId:tab.targetId,flatten:true})).sessionId
        await call('Page.navigate',{url:page})
        let previous = ''
        for (let i=0;i<45;i++) {
            await wait(1000)
            const {result} = await call('Runtime.evaluate',{returnByValue:true,expression:
                "Array.from(document.querySelectorAll('main .module-container-reference :is(iframe,video,source)'), e=>e.src || e.dataset.src).filter(Boolean)"})
            const list = videos(result.value || [])
            if (list.length && i>=3 && previous===list.join('\n')) return list
            previous=list.join('\n')
            if (i===6) console.log('[Behance] 请在浏览器中确认作品已打开，必要时完成验证')
        }
        throw Error('未找到支持的视频，请确认项目可访问并包含公开播放器')
    } finally {
        if (child.exitCode===null) {
            child.stdio[3].write(JSON.stringify({id:++id,method:'Browser.close'})+'\0')
            await Promise.race([closed,wait(2500,undefined,{ref:false})])
            if (child.exitCode===null) child.kill()
        }
        try {rmSync(profile,{recursive:true,force:true,maxRetries:2})} catch {}
    }
}

async function main() {
    const page = process.argv[2]
    if (!/^https:\/\/(?:www\.)?behance\.net\/gallery\/\d+(?:\/[^?#]*)?$/i.test(page)) throw Error('无效的 Behance 作品链接')
    console.log('[Behance] 正在加载视频页面')
    const links = await readProject(page)
    let failed = 0
    for (const [index,link] of links.entries()) {
        console.log('[Behance] 视频 '+(index+1)+' / '+links.length)
        const args = ['--ignore-config','--encoding','utf-8','--no-playlist','--no-simulate','--progress',
            '--newline','--no-color','--print','after_move:FINAL_FILE=%(filepath)s','--ffmpeg-location',process.cwd(),
            '-f','bv*+ba/b','--merge-output-format','mp4','--remux-video','mp4','--no-overwrites',
            '-P',process.argv[3],'-o','%(title)s [%(id)s].%(ext)s','--referer',page,'--',link]
        const task = spawn(join(process.cwd(),'yt-dlp.exe'),args,{windowsHide:true,stdio:'inherit'})
        const [code] = await once(task,'exit')
        if (code!==0) failed++
    }
    if (failed) throw Error('共 '+links.length+' 段，失败 '+failed+' 段')
}
main().catch(error=>{console.error('ERROR: '+error.message);process.exitCode=1})
