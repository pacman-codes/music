from music_bot.audius_recommend import rank_candidates
from music_bot.recommend import artist_key


def candidate(ident, title, artist, genre="Jungle"):
    return {"id":ident,"title":title,"artist":artist,"genre":genre}


def test_rank_unseen_artist_and_genre_with_rejection_precedence():
    reactions=[
        {**candidate("liked","Known","Favorite"),"status":"add"},
        {**candidate("liked2","Known 2","Favorite"),"status":"add"},
        {**candidate("liked3","Known 3","Favorite"),"status":"add"},
        {**candidate("liked4","Known 4","Favorite"),"status":"add"},
        {**candidate("no","Rejected","Favorite"),"status":"never"},
        {**candidate("later","Wait","Favorite"),"status":"later"},
        {**candidate("interesting","Not for me","Favorite"),"status":"interesting"},
    ]
    rows=[
        candidate("random","Random","Unknown","Dubstep"),
        candidate("new","New","Favorite"),
        candidate("no","Different metadata","Favorite"),
        candidate("alias"," rejected ","FAVORITE"),
        candidate("later","Wait","Favorite"),
        candidate("interesting","Not for me","Favorite"),
        candidate("imported","Discovery","Imported","Experimental"),
        candidate("new2","New","Favorite"),
    ]
    result=rank_candidates(rows,reactions,{artist_key("Imported"):3})
    ranked=result["results"]
    ids=[r["id"] for r in ranked]
    assert ids[0]=="new"
    assert set(ids)=={"new","random","imported"}
    assert "positive_artist_reactions" in ranked[0]["reasons"]
    assert "unrated" in ranked[0]["reasons"]
    assert "existing_taste_artist" in next(r["reasons"] for r in ranked if r["id"]=="imported")
    assert result["decisions"]["no"]=="never"


def test_diversity_and_bounded_output():
    rows=[candidate(str(i),str(i),"Same" if i<50 else "Different") for i in range(80)]
    result=rank_candidates(rows,[],{})
    ids=[r["id"] for r in result["results"]]
    assert len(ids)==40
    assert ids[:4]==["0","50","1","51"]
    assert rank_candidates([],[],{})["results"]==[]
