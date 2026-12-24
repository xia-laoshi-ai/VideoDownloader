import {spawn,execFileSync} from 'node:child_process'
import {readFileSync,writeFileSync,appendFileSync,copyFileSync,constants} from 'node:fs'
import {mkdirSync,existsSync, mkdtempSync, rmSync} from 'node:fs'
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

async function saveVimeo(call, page, folder) {
    const id = new URL(page).pathname.split('/')[1]
    async function evaluate(expression) {
        const reply = await call('Runtime.evaluate',{expression,returnByValue:true,awaitPromise:true})
        if (reply.exceptionDetails) throw Error('Vimeo 播放数据读取失败，请检查网络后重试')
        return reply.result.value
    }
    const mediaUrl = value => {
        const url = new URL(value)
        if (url.protocol !== 'https:' || !url.hostname.endsWith('.vimeocdn.com')) throw Error('不支持此媒体来源')
        return JSON.stringify(url.href)
    }
    let playlist, source, title
    const checked = new Set()
    for (let i=0;i<45 && !playlist;i++) {
        await wait(1000)
        const state = await evaluate('('+function () {
            const video = document.querySelector('video')
            if (!video) return null
            if (video.paused && !video.currentTime) {
                video.muted = true
                video.play().catch(()=>{})
            }
            return {path:location.pathname,host:location.hostname,title:document.title,duration:video.duration,
                lists:performance.getEntriesByType('resource').map(e=>e.name).filter(u=>/\/playlist\.(json|m3u8)(?:\?|$)/.test(u))}
        }+')()')
        if (!state || !state.duration || !['vimeo.com','www.vimeo.com'].includes(state.host) ||
            state.path.split('/')[1] !== id) continue
        for (const url of state.lists) {
            if (checked.has(url)) continue
            if (new URL(url).pathname.endsWith('/playlist.m3u8')) {
                mediaUrl(url)
                playlist={hls:url,duration:state.duration}
                title=state.title.split(' | Videos')[0].replace(/ on Vimeo$/,'').replace(/[<>:"/\\|?*\x00-\x1f]/g,'_').slice(0,115)
                break
            }
            const data = await evaluate('fetch('+mediaUrl(url)+').then(r=>r.json())')
            checked.add(url)
            if (!data.video?.some(v=>Math.abs(v.duration-state.duration)<0.6)) continue
            playlist=data
            source=new URL(data.base_url || '.',url)
            title=state.title.split(' | Videos')[0].replace(/ on Vimeo$/,'').replace(/[<>:"/\\|?*\x00-\x1f]/g,'_').slice(0,115)
            break
        }
    }
    if (!playlist) throw Error('未识别到可播放的公开视频，请检查 Vimeo 页面权限')
    if (playlist.hls) return saveHls(playlist.hls,page,folder,title,id,playlist.duration)
    const best = (tracks,codec) => tracks.filter(t=>codec.test(t.codecs) && t.init_segment && t.segments?.length)
        .sort((a,b)=>b.bitrate-a.bitrate)[0]
    const video=best(playlist.video,/^avc/)
    const audio=best(playlist.audio || [],/^mp4a/)
    if (!video || (playlist.audio?.length && !audio)) throw Error('不支持此视频的音画格式')
    const dest=join(folder,title+' ['+id+'].mp4')
    if (existsSync(dest)) throw Error('同名文件已存在，未覆盖')
    const temp=mkdtempSync(join(folder,'.vimeo-'))
    try {
        const args=['-nostdin','-v','error','-n']
        for (const track of [video,audio].filter(Boolean)) {
            console.log(track===video?'试着下画面':'试着下声音')
            const file=join(temp,track===video?'video.mp4':'audio.mp4')
            writeFileSync(file,Buffer.from(track.init_segment,'base64'))
            const base=new URL(track.base_url || '',source)
            const total=track.segments.reduce((n,s)=>n+s.size,0)
            let received=0
            for (const part of track.segments) {
                const url=mediaUrl(new URL(part.url,base))
                const encoded=await evaluate('fetch('+url+').then(r=>{if(!r.ok) throw Error();return r.blob()}).then(blob=>new Promise((ok,fail)=>{const f=new FileReader();f.onload=()=>ok(f.result.split(",")[1]);f.onerror=fail;f.readAsDataURL(blob)}))')
                const bytes=Buffer.from(encoded,'base64')
                const range=new URL(part.url,base).searchParams.get('range')?.match(/^(\d+)-(\d+)$/)
                const expected=range ? Number(range[2])-Number(range[1])+1 : part.size
                if (bytes.length!==expected) throw Error('视频分段不完整')
                appendFileSync(file,bytes)
                received+=part.size
                console.log('DY_BYTES '+received+' '+total)
            }
            args.push('-i',file)
        }
        console.log('合并画面与声音')
        const output=join(temp,'result.mp4')
        const proc=spawn(join(process.cwd(),'ffmpeg.exe'),[...args,'-c','copy',output],{windowsHide:true,stdio:'inherit'})
        if ((await once(proc,'exit'))[0]!==0) throw Error('视频合并失败')
        copyFileSync(output,dest,constants.COPYFILE_EXCL)
        console.log('FINAL_FILE='+dest)
    } finally {rmSync(temp,{recursive:true,force:true})}
}

function noteData() {
    if (!/^(www\.|m\.)?xiaohongshu\.com$/.test(location.hostname)) return
    const id=location.pathname.split('/').filter(Boolean).at(-1)
    const state=window.__INITIAL_STATE__
    const note=state?.note?.noteDetailMap?.[id]?.note || state?.noteData?.data?.noteData
    if (!note || (note.noteId && note.noteId!==id)) return
    if (note.type==='video') return {video:true,page:location.href}
    if (!note.imageList?.length) return
    return {title:note.title || id,images:note.imageList.map(img=>[...new Set([
        img.urlDefault,img.infoList?.find(i=>i.imageScene==='WB_DFT')?.url,img.url,img.urlPre
    ].filter(Boolean))])}
}
function imageTitle(title) {
    const name=Array.from(title.trim().replace(/[<>:"/\\|?*\x00-\x1f]/g,'_')).slice(0,80).join('').replace(/[. ]+$/,'') || '小红书'
    return /^(con|prn|aux|nul|com\d|lpt\d)(\.|$)/i.test(name)?'_'+name:name
}
function jpg(bytes,ext) {
    if(ext==='jpg') return bytes
    return execFileSync(join(process.cwd(),'ffmpeg.exe'),['-v','error','-i','pipe:0','-frames:v','1',
        '-c:v','mjpeg','-q:v','2','-pix_fmt','yuvj444p','-f','image2pipe','pipe:1'],
        {input:bytes,windowsHide:true,maxBuffer:64*1024*1024,stdio:['pipe','pipe','ignore']})
}
async function downloadImages(note,folder) {
    const total=note.images.length
    const title=imageTitle(note.title)
    console.log('XHS_IMAGES 0 '+total)
    for (const [i,links] of note.images.entries()) {
        let bytes,ext
        for (const link of links) {
            try {
                const u=new URL(link,'https://www.xiaohongshu.com')
                if (!u.hostname.endsWith('.xhscdn.com') || u.port || !/^https?:$/.test(u.protocol)) continue
                u.protocol='https:'
                const res=await fetch(u,{headers:{Referer:'https://www.xiaohongshu.com/'},redirect:'error',signal:AbortSignal.timeout(25000)})
                if (!res.ok) continue
                bytes=Buffer.from(await res.arrayBuffer())
                const sig=bytes.toString('hex',0,12)
                ext=sig.startsWith('ffd8ff')?'jpg':sig.startsWith('89504e470d0a1a0a')?'png':
                    /^52494646........57454250/.test(sig)?'webp':sig.startsWith('47494638')?'gif':
                    sig.endsWith('6674797061766966')?'avif':null
                if (ext) break
            } catch {}
        }
        if (!ext) throw Error('第 '+(i+1)+' 张图片下载失败，已保留前 '+i+' 张')
        let data
        try {
            data=jpg(bytes,ext)
            if(data.readUInt16BE()!==0xffd8) throw Error()
        } catch {throw Error('第 '+(i+1)+' 张图片转为 JPG 失败')}
        if(total>1 && i===0) {
            for(let n=1;;n++) {
                const dir=join(folder,title+(n===1?'':' ('+n+')'))
                try {mkdirSync(dir);folder=dir;break}
                catch(e){if(e.code!=='EEXIST') throw Error('无法创建笔记文件夹，请检查保存位置')}
            }
        }
        const name=title+'_'+String(i+1).padStart(2,'0')
        let file
        for(let n=1;;n++) {
            file=join(folder,name+(n===1?'':' ('+n+')')+'.jpg')
            try {writeFileSync(file,data,{flag:'wx'});break}
            catch(e){if(e.code!=='EEXIST') throw Error('图片保存失败，请检查目录、空间和文件名长度')}
        }
        console.log('XHS_IMAGES '+(i+1)+' '+total)
        if (i+1===total) console.log('FINAL_FILE='+file)
    }
}
async function readNote(call) {
    for(let i=0;i<12;i++){
        await wait(1000)
        const {result}=await call('Runtime.evaluate',{expression:'('+noteData+')()',returnByValue:true})
        if(result.value) return result.value
        if(i===5) console.log('[小红书] 正在后台读取笔记，请稍候')
    }
    throw Error('未读取到笔记，请确认链接完整、已登录且能查看该笔记')
}
async function readProject(page,xhs=false) {
    const browser = [process.env.ProgramFiles, process.env['ProgramFiles(x86)'], process.env.LOCALAPPDATA]
        .filter(Boolean).flatMap(dir => [join(dir,'Google/Chrome/Application/chrome.exe'),
            join(dir,'Microsoft/Edge/Application/msedge.exe')]).find(existsSync)
    if (!browser) throw Error('需要 Chrome 或 Edge 才能打开作品')
    const profile = mkdtempSync(join(tmpdir(),'behance-'))
    const child = spawn(browser, ['--headless=new','--no-first-run','--no-default-browser-check','--disable-extensions',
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
        if(xhs && process.argv[4]==='--cookies'){
            const cookies=[]
            for(const row of readFileSync(process.argv[5],'utf8').split(/\r?\n/)){
                const [domain,sub,path,secure,expires,name,value]=row.replace(/^#HttpOnly_/,'').split('\t')
                if(!/^\.?(www\.)?xiaohongshu\.com$/i.test(domain)||!name||!value||(+expires>0 && +expires<Date.now()/1000)) continue
                cookies.push({name,value,path,secure:secure==='TRUE',httpOnly:row.startsWith('#HttpOnly_'),
                    ...(sub==='TRUE'?{domain}:{url:'https://'+domain.replace(/^\./,'')+'/'})})
            }
            if(cookies.length) await call('Network.setCookies',{cookies})
        }
        await call('Page.navigate',{url:page})
        if(xhs) return await readNote(call)
        if (new URL(page).hostname==='vimeo.com') return await saveVimeo(call,page,process.argv[3])
        let previous = ''
        for (let i=0;i<45;i++) {
            await wait(1000)
            const {result} = await call('Runtime.evaluate',{returnByValue:true,expression:
                "Array.from(document.querySelectorAll('main .module-container-reference :is(iframe,video,source)'), e=>e.src || e.dataset.src).filter(Boolean)"})
            const list = videos(result.value || [])
            if (list.length && i>=3 && previous===list.join('\n')) return list
            previous=list.join('\n')
            if (i===6) console.log('[Behance] 正在后台加载作品')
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
    if (/^https:\/\/(?:(?:www\.|m\.)?xiaohongshu\.com|(?:www\.)?xhslink\.com)\//i.test(page)){
        console.log('[小红书] 正在识别笔记')
        const note=await readProject(page,true).catch(()=>{
            console.log('[小红书] 未识别到笔记，正在直接尝试视频下载')
            return {video:true,page}
        })
        if(!note.video) return downloadImages(note,process.argv[3])
        const task=spawn(join(process.cwd(),'yt-dlp.exe'),['--ignore-config','--encoding','utf-8','--no-playlist',
            '--no-simulate','--newline','--progress','--no-color','--print','after_move:FINAL_FILE=%(filepath)s',
            '--ffmpeg-location',process.cwd(),'-f','bv*+ba/b','--merge-output-format','mp4','--remux-video','mp4',
            '--no-overwrites','-P',process.argv[3],'-o','%(title)s.%(ext)s',...process.argv.slice(4),'--',note.page],
            {windowsHide:true,stdio:'inherit'})
        process.exitCode=(await once(task,'exit'))[0]??1
        if(process.exitCode) throw Error('小红书下载失败，请在浏览器确认链接可访问，完成登录或验证后更新 Cookies 再试')
        return
    }
    if (/^https:\/\/vimeo\.com\/\d+$/.test(page)) {
        console.log('[Vimeo] 正在加载视频页面')
        await readProject(page)
        return
    }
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

async function saveHls(url,page,folder,title,id,duration) {
    const dest=join(folder,title+' ['+id+'].mp4')
    if (existsSync(dest)) throw Error('同名文件已存在，未覆盖')
    const temp=mkdtempSync(join(folder,'.vimeo-'))
    try {
        console.log('[Vimeo] 正在下载 HLS 视频')
        const task=spawn(join(process.cwd(),'yt-dlp.exe'),['--ignore-config','--no-playlist',
            '--ffmpeg-location',process.cwd(),'--referer',page,'--quiet','--progress','--newline',
            '--progress-template','download:DY_BYTES %(progress.downloaded_bytes)s %(progress.total_bytes,progress.total_bytes_estimate|0)s',
            '--abort-on-unavailable-fragments','-N','4','-f','bv*+ba/b','--merge-output-format','mp4',
            '--remux-video','mp4','-P',temp,'-o','video.%(ext)s','-a','-'],
            {windowsHide:true,stdio:['pipe','pipe','pipe']})
        task.stdin.on('error',()=>{})
        task.stdin.end(url+'\n')
        let failed=''
        task.stderr.on('data',chunk=>{failed+=chunk.toString().match(/HTTP Error \d+|Unsupported URL|No video formats|Invalid URL/g)?.[0] || ''})
        let buffer=''
        task.stdout.on('data',chunk=>{
            const rows=(buffer+chunk).split('\n')
            buffer=rows.pop()
            for (const row of rows) if (/^DY_BYTES \d+ \d+\s*$/.test(row)) console.log(row.trim())
        })
        if ((await once(task,'close'))[0]!==0 || !existsSync(join(temp,'video.mp4')))
            throw Error('HLS 下载失败，请检查网络或播放权限 '+failed.slice(0,24))
        const output=join(temp,'video.mp4')
        verifyDuration(output,duration)
        copyFileSync(output,dest,constants.COPYFILE_EXCL)
        console.log('FINAL_FILE='+dest)
    } finally {rmSync(temp,{recursive:true,force:true})}
}

function verifyDuration(file,duration) {
    const actual=Number(execFileSync(join(process.cwd(),'ffprobe.exe'),
        ['-v','error','-select_streams','v:0','-show_entries','stream=duration','-of','csv=p=0',file],
        {windowsHide:true,encoding:'utf8'}))
    if (!Number.isFinite(actual) || Math.abs(actual-duration)>0.6)
        throw Error('下载的视频时长与播放器不符，请重试')
}
